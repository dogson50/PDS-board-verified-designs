#!/usr/bin/env python3
"""Download and check the SoC demo through one recorded UART session.

Example:
    python tools/test_soc_uart.py COM5 software/build/app.bin \
        --bitstream build/soc_demo_bitstream/output.sbit

The optional bitstream is hashed for traceability only. This script never
programs the FPGA. Firmware transfer reuses uart_download's protocol and retries.
"""

import argparse
import hashlib
import json
import math
import re
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

from uart_download import (
    ACK,
    CMD_HALT,
    CMD_PING,
    CMD_RUN,
    CMD_WRITE,
    arm_loader_entry,
    frame,
    resolve_port,
    serial,
    transact,
)


EXPECTED_START_TEXT = "SoC demo started"
EXPECTED_RESET_TEXT = "reset_vector=0x00002000"
HEARTBEAT_RE = re.compile(r"(?<![A-Za-z0-9_])heartbeat=0x([0-9a-fA-F]{8})(?![0-9a-fA-F])")


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_application_output(received: bytes) -> dict:
    """Evaluate complete received bytes; matching is never done per read chunk.

    A duplicate or decreasing heartbeat makes the check fail even when the
    stream also contains three increasing values. Matching is performed after
    the whole capture is joined, so a token split across serial read chunks is
    still recognized.
    """
    text = received.decode("ascii", errors="replace")
    values = [int(match.group(1), 16) for match in HEARTBEAT_RE.finditer(text)]
    increasing = len(values) >= 3 and all(a < b for a, b in zip(values, values[1:]))
    started = EXPECTED_START_TEXT in text
    reset_vector = bool(re.search(r"reset_vector=0x00002000(?![0-9a-fA-F])", text))
    failures = []
    if not started:
        failures.append(f"missing {EXPECTED_START_TEXT!r}")
    if not reset_vector:
        failures.append(f"missing {EXPECTED_RESET_TEXT!r}")
    if len(values) < 3:
        failures.append(f"only {len(values)} heartbeat value(s); at least 3 required")
    elif not increasing:
        failures.append("heartbeat values are not strictly increasing")
    return {
        "success": started and reset_vector and increasing,
        "started_seen": started,
        "reset_vector_seen": reset_vector,
        "heartbeat_count": len(values),
        "heartbeat_values": values,
        "heartbeat_hex": [f"0x{value:08x}" for value in values],
        "heartbeat_strictly_increasing": increasing,
        "failures": failures,
        "received_bytes": len(received),
    }


def escaped_bytes(data: bytes) -> str:
    return "".join(chr(value) if 32 <= value <= 126 else f"\\x{value:02x}"
                   for value in data)


class SessionRecorder:
    """Write every received byte immediately, including protocol replies.

    uart_download intentionally resets the host RX buffer between commands.
    The proxy first saves queued bytes as ``discarded_before_command`` so they
    are not lost from the evidence, then performs the usual buffer reset.
    """

    def __init__(self, port, output_dir: Path):
        self.port = port
        self.current_step = None
        self.rx_count = 0
        self.rx_file = (output_dir / "rx.bin").open("wb")
        self.transcript = (output_dir / "transcript.txt").open("w", encoding="utf-8")

    def __getattr__(self, name):
        return getattr(self.port, name)

    def note(self, message: str) -> None:
        self.transcript.write(f"{utc_now()} {message}\n")
        self.transcript.flush()

    def record_rx(self, data: bytes, kind: str) -> None:
        if not data:
            return
        start = self.rx_count
        self.rx_file.write(data)
        self.rx_file.flush()
        self.rx_count += len(data)
        self.note(f"RX {kind} [{start}:{self.rx_count}] {data.hex(' ')}  {escaped_bytes(data)}")
        if self.current_step is not None:
            self.current_step["rx_reads"].append({
                "time_utc": utc_now(), "kind": kind, "raw_offset": start,
                "length": len(data), "hex": data.hex(),
            })

    def read(self, count: int = 1) -> bytes:
        data = self.port.read(count)
        self.record_rx(data, "response" if self.current_step is not None else "application")
        return data

    def reset_input_buffer(self) -> None:
        queued = self.port.in_waiting
        if queued:
            self.record_rx(self.port.read(queued), "discarded_before_command")
        self.port.reset_input_buffer()

    def write(self, packet: bytes) -> int:
        if self.current_step is not None:
            self.current_step["attempt_count"] += 1
        self.note(f"TX frame {len(packet)} byte(s): {packet.hex(' ')}")
        return self.port.write(packet)

    def send_break(self, duration: float) -> None:
        self.note(f"TX BREAK duration={duration:g}s")
        return self.port.send_break(duration=duration)

    def close_logs(self) -> None:
        self.rx_file.close()
        self.transcript.close()


def save_result(output_dir: Path, result: dict) -> None:
    """Replace JSON atomically so failed sessions retain completed steps."""
    result["updated_utc"] = utc_now()
    temporary = output_dir / "result.json.tmp"
    temporary.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    temporary.replace(output_dir / "result.json")


def open_uart(port_name: str):
    # Set DTR/RTS before opening, exactly as the existing download utility does.
    port = serial.Serial(
        port=None, baudrate=921600, timeout=0.05, write_timeout=2,
        bytesize=serial.EIGHTBITS, parity=serial.PARITY_NONE,
        stopbits=serial.STOPBITS_ONE, xonxoff=False, rtscts=False, dsrdtr=False,
    )
    port.port = port_name
    port.dtr = False
    port.rts = False
    port.open()
    return port


def protocol_step(recorder: SessionRecorder, result: dict, output_dir: Path,
                  command: int, label: str, address: int = 0, payload: bytes = b"",
                  timeout: float = 2.0, before_attempt=None) -> None:
    step = {
        "label": label, "command": command, "address": f"0x{address:08x}",
        "payload_bytes": len(payload), "started_utc": utc_now(), "status": "running",
        "attempt_count": 0, "rx_offset_start": recorder.rx_count, "rx_reads": [],
        "ack_hex": None,
    }
    result["steps"].append(step)
    recorder.current_step = step
    save_result(output_dir, result)
    try:
        transact(recorder, frame(command, address, payload), label,
                 timeout=timeout, before_attempt=before_attempt)
        # transact returns only when a real read returned this ACK byte.
        step["ack_hex"] = f"0x{ACK:02x}"
        step["status"] = "acknowledged"
        print(f"{label}: ACK 0x{ACK:02x}", flush=True)
    except BaseException as exc:
        step["status"] = "failed"
        step["error"] = f"{type(exc).__name__}: {exc}"
        raise
    finally:
        step["completed_utc"] = utc_now()
        step["rx_offset_end"] = recorder.rx_count
        recorder.current_step = None
        save_result(output_dir, result)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Download the SoC demo and verify its UART startup/heartbeats")
    parser.add_argument("port", help="serial port such as COM5, or 'auto'")
    parser.add_argument("binary", type=Path, help="raw RV32 firmware binary")
    parser.add_argument("--address", type=lambda value: int(value, 0), default=0x2000,
                        help="Boot SRAM byte address (default: 0x2000)")
    parser.add_argument("--chunk", type=int, default=1024,
                        help="WRITE payload size, 1..1024 bytes (default: 1024)")
    parser.add_argument("--monitor-seconds", type=float, default=8.0,
                        help="application capture duration after RUN (default: 8)")
    parser.add_argument("--output-dir", type=Path, default=Path("validation/hardware_uart"),
                        help="parent of timestamped evidence directory")
    parser.add_argument("--bitstream", type=Path,
                        help="record this file's SHA-256 only; FPGA programming is not performed")
    return parser


def validate_args(parser, args) -> bytes:
    if not 1 <= args.chunk <= 1024:
        parser.error("--chunk must be between 1 and 1024 bytes")
    if not math.isfinite(args.monitor_seconds) or args.monitor_seconds <= 0:
        parser.error("--monitor-seconds must be finite and greater than zero")
    if args.address < 0 or args.address > 0xffff or args.address % 4:
        parser.error("--address must be a 4-byte-aligned Boot SRAM address")
    if not args.binary.is_file():
        parser.error(f"binary does not exist: {args.binary}")
    image = args.binary.read_bytes()
    if not image or args.address + len(image) > 0x10000:
        parser.error("binary must be non-empty and fit inside Boot SRAM 0x00000000..0x0000ffff")
    if args.bitstream is not None and not args.bitstream.is_file():
        parser.error(f"bitstream does not exist: {args.bitstream}")
    return image


def main(argv=None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    image = validate_args(parser, args)
    output_dir = args.output_dir.resolve() / datetime.now().strftime("%Y%m%d_%H%M%S_%f")
    output_dir.mkdir(parents=True, exist_ok=False)
    application = bytearray()
    result = {
        "success": False, "status": "running", "started_utc": utc_now(),
        "requested_port": args.port, "port": None, "baud": 921600, "format": "8N1",
        "dtr": False, "rts": False, "same_serial_session": True,
        "binary": str(args.binary.resolve()), "binary_sha256": hashlib.sha256(image).hexdigest(),
        "binary_bytes": len(image), "address": f"0x{args.address:08x}",
        "chunk": args.chunk, "monitor_seconds": args.monitor_seconds,
        "bitstream": str(args.bitstream.resolve()) if args.bitstream else None,
        "bitstream_sha256": sha256(args.bitstream) if args.bitstream else None,
        "bitstream_programmed": False, "script_sha256": sha256(Path(__file__)),
        "protocol_script_sha256": sha256(Path(__file__).with_name("uart_download.py")),
        "steps": [], "checks": None,
        "artifacts": {
            "all_rx": "rx.bin", "application_rx": "application_rx.bin",
            "application_text": "application_uart.txt", "transcript": "transcript.txt",
            "result": "result.json",
        },
    }
    port = None
    recorder = None
    app_file = (output_dir / "application_rx.bin").open("wb")
    (output_dir / "application_uart.txt").write_text("", encoding="utf-8")
    # Create evidence files even when opening the port fails.
    (output_dir / "rx.bin").touch()
    (output_dir / "transcript.txt").touch()
    save_result(output_dir, result)
    print(f"Evidence: {output_dir}", flush=True)
    try:
        result["port"] = resolve_port(args.port)
        save_result(output_dir, result)
        port = open_uart(result["port"])
        recorder = SessionRecorder(port, output_dir)
        recorder.note(f"Opened {result['port']} 921600 8N1, DTR=0 RTS=0")
        time.sleep(0.05)
        recorder.reset_input_buffer()
        protocol_step(recorder, result, output_dir, CMD_PING, "BREAK + PING",
                      before_attempt=arm_loader_entry)
        time.sleep(0.02)
        protocol_step(recorder, result, output_dir, CMD_HALT, "HALT")
        for offset in range(0, len(image), args.chunk):
            block = image[offset:offset + args.chunk]
            protocol_step(recorder, result, output_dir, CMD_WRITE,
                          f"WRITE 0x{args.address + offset:08x}", args.address + offset,
                          block, timeout=3.0)
        protocol_step(recorder, result, output_dir, CMD_RUN, "RUN")

        result["monitor_started_utc"] = utc_now()
        deadline = time.monotonic() + args.monitor_seconds
        print(f"Monitoring for {args.monitor_seconds:g} s...", flush=True)
        while time.monotonic() < deadline:
            chunk = recorder.read(port.in_waiting or 1)
            if chunk:
                application.extend(chunk)
                app_file.write(chunk)
                app_file.flush()
                # This readable snapshot is built from the complete stream.
                (output_dir / "application_uart.txt").write_text(
                    application.decode("ascii", errors="replace"), encoding="utf-8")
        result["checks"] = parse_application_output(bytes(application))
        if not result["checks"]["success"]:
            raise RuntimeError("; ".join(result["checks"]["failures"]))
        result["success"] = True
        result["status"] = "passed"
        print(f"SOC_UART_PASS: {result['checks']['heartbeat_count']} strictly increasing heartbeats", flush=True)
        return 0
    except BaseException as exc:
        result["status"] = "failed"
        result["error"] = f"{type(exc).__name__}: {exc}"
        print(f"SOC_UART_FAIL: {result['error']}", file=sys.stderr, flush=True)
        return 130 if isinstance(exc, KeyboardInterrupt) else 1
    finally:
        if result["checks"] is None:
            result["checks"] = parse_application_output(bytes(application))
        result["completed_utc"] = utc_now()
        result["total_rx_bytes"] = recorder.rx_count if recorder is not None else 0
        if recorder is not None:
            recorder.note(f"Session {result['status']}")
        if port is not None:
            try:
                port.close()
            except Exception as exc:
                result["close_error"] = f"{type(exc).__name__}: {exc}"
        app_file.close()
        if recorder is not None:
            recorder.close_logs()
        (output_dir / "application_uart.txt").write_text(
            application.decode("ascii", errors="replace"), encoding="utf-8")
        save_result(output_dir, result)


if __name__ == "__main__":
    raise SystemExit(main())
