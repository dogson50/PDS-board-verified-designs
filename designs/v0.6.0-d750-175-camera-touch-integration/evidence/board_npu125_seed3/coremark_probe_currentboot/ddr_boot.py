"""XSBI application images and the XBU1 software UART boot protocol.

This talks to the running BRAM boot program. The existing hardware loader
still installs that small program using tools/uart_download.py.
"""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
import struct
import time
import zlib

MAGIC = b"XSBI"
WIRE_MAGIC = b"XBU1"
BASE, LIMIT = 0x84000000, 0x87FFFFFF
CHUNK = 1024

def make_image(data: bytes, memory_bytes: int, load: int = BASE, entry: int = BASE) -> bytes:
    header = struct.pack("<4s6I", MAGIC, 1, load, entry, len(data), memory_bytes,
                         zlib.crc32(data))
    image = header + struct.pack("<I", zlib.crc32(header)) + data
    parse_image(image)
    return image

def parse_image(image: bytes) -> dict:
    if len(image) < 32:
        raise ValueError("truncated image header")
    magic, version, load, entry, length, memory, crc, hcrc = struct.unpack("<4s7I", image[:32])
    if magic != MAGIC or version != 1 or zlib.crc32(image[:28]) != hcrc:
        raise ValueError("invalid image header or header CRC")
    if (load & 31 or entry & 3 or load < BASE or load > LIMIT or length == 0 or
            length > LIMIT - load + 1 or memory > LIMIT - load + 1 or memory & 3 or
            memory < ((length + 3) & ~3) or not load <= entry < load + length):
        raise ValueError("invalid application range, alignment or entry")
    if len(image) != 32 + length or zlib.crc32(image[32:]) != crc:
        raise ValueError("truncated/trailing image or payload CRC failure")
    return dict(load=load, entry=entry, file_bytes=length, memory_bytes=memory, crc32=crc,
                sha256=hashlib.sha256(image).hexdigest())

def frame(command: int, offset: int = 0, payload: bytes = b"") -> bytes:
    header = struct.pack("<III", command, offset, len(payload))
    return WIRE_MAGIC + header + payload + struct.pack("<I", zlib.crc32(header + payload))

def transact(port, packet: bytes, *, timeout: float = 3, retries: int = 3) -> None:
    for attempt in range(retries):
        port.write(packet)
        port.flush()
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            b = port.read(1)
            if b == b"\x79":
                return
            if b == b"\x1f":
                break
        if attempt + 1 == retries:
            raise RuntimeError("boot command rejected or timed out")
        time.sleep(0.05)

def main() -> None:
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest="action", required=True)
    pack = sub.add_parser("pack")
    pack.add_argument("binary", type=Path)
    pack.add_argument("output", type=Path)
    pack.add_argument("--memory-bytes", type=lambda x: int(x, 0), required=True)
    pack.add_argument("--entry", type=lambda x: int(x, 0), default=BASE)
    check = sub.add_parser("inspect")
    check.add_argument("image", type=Path)
    for name in ("send", "sd"):
        s = sub.add_parser(name)
        s.add_argument("port")
        s.add_argument("--monitor-seconds", type=float, default=30)
        s.add_argument("--expect-text", default="DDR_APP_PASS")
        if name == "send":
            s.add_argument("image", type=Path)
    a = p.parse_args()
    if a.action == "pack":
        image = make_image(a.binary.read_bytes(), a.memory_bytes, entry=a.entry)
        a.output.write_bytes(image)
        print(json.dumps(parse_image(image), indent=2))
        return
    if a.action == "inspect":
        print(json.dumps(parse_image(a.image.read_bytes()), indent=2))
        return
    if a.monitor_seconds <= 0:
        raise ValueError("monitor-seconds must be positive")
    image = a.image.read_bytes() if a.action == "send" else None
    if image is not None:
        print(json.dumps(parse_image(image)))
    import serial
    port = serial.Serial(port=None, baudrate=921600, timeout=0.05, write_timeout=5,
                         xonxoff=False, rtscts=False, dsrdtr=False)
    port.dtr = False; port.rts = False; port.port = a.port
    with port:
        if image is not None:
            transact(port, frame(1, payload=image[:32]))
            for offset in range(0, len(image) - 32, CHUNK):
                transact(port, frame(2, offset, image[32 + offset:32 + offset + CHUNK]))
                print(f"\r{min(offset + CHUNK, len(image)-32)}/{len(image)-32}", end="", flush=True)
            print()
            # EXEC is sent once: a lost ACK must not trigger a second execute
            # packet into an already-running application's UART protocol.
            transact(port, frame(3, len(image) - 32), timeout=30, retries=1)
        else:
            transact(port, frame(4), timeout=120, retries=1)
        received = bytearray()
        end = time.monotonic() + a.monitor_seconds
        while time.monotonic() < end:
            data = port.read(port.in_waiting or 1)
            if data:
                received.extend(data)
                print(data.decode("ascii", errors="replace"), end="", flush=True)
                if a.expect_text.encode("ascii") in received:
                    return
        raise RuntimeError(f"application did not emit {a.expect_text!r}")

if __name__ == "__main__":
    main()
