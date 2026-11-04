#!/usr/bin/env python3
"""通过 COM7 下载本版本 CPU 固件。

下载协议先用 BREAK 唤醒 FPGA 内置 loader，再发送带 CRC 的分包数据。
本版本的 ``freertos_demo.bin`` 是 XSFWDDR1 包：其中包含 SRAM loader 和
写入 0x84300000 的 DDR 应用，不能把整个文件当作裸 SRAM 镜像处理。
"""
import argparse
import struct
import sys
import time
import zlib

try:
    import serial
    from serial.tools import list_ports
except ImportError:
    print("pyserial is required: python -m pip install pyserial", file=sys.stderr)
    raise

MAGIC = bytes((0x55, 0xAA, 0x5A, 0xA5))
CMD_WRITE, CMD_RUN, CMD_HALT, CMD_PING = 1, 2, 3, 4
ACK = 0x79
LOADER_BREAK_SECONDS = 0.020
LOADER_BREAK_SETTLE_SECONDS = 0.005


def frame(command: int, address: int = 0, payload: bytes = b"") -> bytes:
    header = bytes((command,)) + struct.pack("<II", address, len(payload))
    crc = zlib.crc32(header + payload) & 0xFFFFFFFF
    return MAGIC + header + payload + struct.pack("<I", crc)


def arm_loader_entry(port) -> None:
    """Send the out-of-band BREAK required before a running CPU accepts PING.

    The FPGA recognizes a continuous low RX level as BREAK, opens a short PING
    window, and temporarily blocks application UART traffic.  Resetting the PC
    input buffer after BREAK removes any application text that finished before
    the block took effect, so the following single-byte loader ACK is unambiguous.
    An already-active loader safely ignores the BREAK framing-error bytes.
    """
    # 清掉应用层残留字符，保证后面读到的 ACK 一定来自 loader。
    port.reset_input_buffer()
    port.send_break(duration=LOADER_BREAK_SECONDS)
    time.sleep(LOADER_BREAK_SETTLE_SECONDS)
    port.reset_input_buffer()


def transact(port, packet: bytes, label: str, timeout: float = 2.0, retries: int = 3,
             before_attempt=None) -> None:
    last_error = None
    for attempt in range(1, retries + 1):
        port.reset_input_buffer()
        if before_attempt is not None:
            # 每次 PING 重试都重新发 BREAK；FPGA 的唤醒窗口短于事务超时。
            before_attempt(port)
        port.write(packet)
        port.flush()
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            response = port.read(1)
            if response:
                if response[0] == ACK:
                    return
                last_error = RuntimeError(f"{label}: target returned 0x{response[0]:02x}")
                break
        else:
            last_error = TimeoutError(f"{label}: no response")
        if attempt != retries:
            time.sleep(0.05)
    raise last_error


def ddr_frame(command: int, address: int = 0, payload: bytes = b"") -> bytes:
    return b"XSD1" + frame(command, address, payload)[len(MAGIC):]


def download_image(port, image: bytes, address: int = 0x2000, chunk: int = 1024,
                   run: bool = True, progress=None) -> dict:
    """Download legacy raw SRAM binaries or a CRC-checked staged DDR bundle."""
    from package_firmware import MAGIC as BUNDLE_MAGIC, parse_bundle
    staged = image.startswith(BUNDLE_MAGIC)
    if staged:
        if address != 0x2000:
            raise ValueError("staged DDR loader must start at 0x2000")
        loader, app_address, application = parse_bundle(image)
    else:
        loader, app_address, application = image, 0, b""
    if not loader or address < 0 or address + len(loader) > (0xfc00 if staged else 0x10000):
        raise ValueError("loader/image exceeds reserved Boot SRAM")
    if not 1 <= chunk <= 1024:
        raise ValueError("chunk must be 1..1024 bytes")
    transact(port, frame(CMD_PING), "PING", before_attempt=arm_loader_entry)
    time.sleep(.02)
    transact(port, frame(CMD_HALT), "HALT")
    for offset in range(0, len(loader), chunk):
        block = loader[offset:offset + chunk]
        transact(port, frame(CMD_WRITE, address + offset, block), "SRAM WRITE", timeout=3)
        if progress: progress("SRAM", offset + len(block), len(loader))
    if staged:
        transact(port, frame(CMD_RUN), "LOADER RUN")
        ready = bytearray()
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline and b"DDR_LOADER_READY" not in ready:
            ready.extend(port.read(port.in_waiting or 1))
        if b"DDR_LOADER_READY" not in ready:
            raise RuntimeError("SRAM DDR loader did not start: " + ready.decode("ascii", errors="replace"))
        transact(port, ddr_frame(CMD_PING), "DDR PING")
        for offset in range(0, len(application), chunk):
            block = application[offset:offset + chunk]
            transact(port, ddr_frame(CMD_WRITE, app_address + offset, block), "DDR WRITE", timeout=3)
            if progress: progress("DDR", offset + len(block), len(application))
        if run:
            transact(port, ddr_frame(CMD_RUN), "DDR CRC + RUN", timeout=8)
    elif run:
        transact(port, frame(CMD_RUN), "RUN")
    return dict(staged=staged, loader_bytes=len(loader), application_bytes=len(application),
                application_address=app_address, application_started=run)


def resolve_port(requested: str) -> str:
    if requested.lower() != "auto":
        return requested

    ports = list(list_ports.comports())
    if not ports:
        raise RuntimeError("no serial ports were detected")

    preferred = []
    for info in ports:
        description = (info.description or "").upper()
        if ((info.vid == 0x1A86 and info.pid in (0x7523, 0x5523))
                or "CH340" in description or "CH341" in description):
            preferred.append(info)

    if len(preferred) == 1:
        selected = preferred[0]
    elif len(preferred) > 1:
        details = "\n".join(
            f"  {info.device}: {info.description} [{info.hwid}]" for info in preferred
        )
        raise RuntimeError(f"multiple board-like UART ports were found:\n{details}")
    else:
        details = "\n".join(
            f"  {info.device}: {info.description} [{info.hwid}]" for info in ports
        )
        raise RuntimeError(
            "the Shengteng Pro CH340 USB-UART was not detected. Connect the board's "
            "separate USB-to-UART Type-C port and the RXD<->TX / TXD<->RX jumpers. "
            "An FTDI 0403:6010 COM port belongs to the JTAG adapter and is not the "
            "C24/B24 board UART. Pass COMx explicitly only if it is physically wired.\n"
            + details
        )

    print(f"Auto-selected {selected.device}: {selected.description} [{selected.hwid}]")
    return selected.device


def monitor_output(port, seconds: float) -> bytes:
    deadline = time.monotonic() + seconds
    received = bytearray()
    print(f"Monitoring application UART for {seconds:g} s...")
    while time.monotonic() < deadline:
        chunk = port.read(port.in_waiting or 1)
        if not chunk:
            continue
        received.extend(chunk)
        escaped = "".join(
            chr(value) if 32 <= value <= 126 else f"\\x{value:02x}" for value in chunk
        )
        print(f"RX {chunk.hex(' ')}  {escaped}")
    print(f"Monitor complete: {len(received)} byte(s)")
    return bytes(received)


def main() -> int:
    parser = argparse.ArgumentParser(description="Download raw SRAM or staged DDR firmware over UART")
    parser.add_argument("port", help="serial port such as COM21, or 'auto'")
    parser.add_argument("binary", help="raw RV32 binary")
    parser.add_argument("--baud", type=int, choices=(921600,), default=921600)
    parser.add_argument("--address", type=lambda x: int(x, 0), default=0x2000,
                        help="Boot SRAM byte address; default 0x2000 matches RESET_VECTOR_ADDR")
    parser.add_argument("--chunk", type=int, default=1024)
    parser.add_argument("--no-run", action="store_true")
    parser.add_argument("--monitor-seconds", type=float, default=0.0,
                        help="print application bytes after RUN using the same open port")
    parser.add_argument("--expect-text", default=None,
                        help="fail unless this ASCII text appears during monitoring")
    args = parser.parse_args()

    if not 1 <= args.chunk <= 1024:
        raise ValueError("--chunk must be between 1 and 1024 bytes")

    if args.monitor_seconds < 0:
        raise ValueError("--monitor-seconds must be non-negative")

    image = open(args.binary, "rb").read()
    if not image:
        raise ValueError("binary image is empty")

    port_name = resolve_port(args.port)
    port = serial.Serial(
        port=None, baudrate=args.baud, timeout=0.05, write_timeout=2,
        bytesize=serial.EIGHTBITS, parity=serial.PARITY_NONE,
        stopbits=serial.STOPBITS_ONE, xonxoff=False, rtscts=False, dsrdtr=False,
    )
    port.port = port_name
    port.dtr = False
    port.rts = False
    port.open()
    try:
        time.sleep(0.05)
        port.reset_input_buffer()
        def progress(stage, done, total):
            print(f"\r{stage} {done}/{total} bytes", end="", flush=True)
        result = download_image(port, image, args.address, args.chunk, not args.no_run, progress)
        print()
        if not args.no_run:
            print("RUN: ACK; " + ("DDR image CRC verified" if result['staged'] else "CPU released from reset"))
            received = monitor_output(port, args.monitor_seconds) if args.monitor_seconds else b""
            if args.expect_text is not None:
                expected = args.expect_text.encode("ascii")
                if expected not in received:
                    raise RuntimeError(
                        f"expected application text {args.expect_text!r} was not received"
                    )
        elif args.expect_text is not None:
            raise ValueError("--expect-text requires RUN; remove --no-run")
    finally:
        port.close()
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1)
