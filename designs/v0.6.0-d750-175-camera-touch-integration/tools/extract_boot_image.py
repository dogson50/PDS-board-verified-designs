#!/usr/bin/env python3
"""Extract the byte image loaded at Boot SRAM address 0x2000 from a PDS memh."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path


def extract(source: Path, destination: Path, start_word: int = 0x800) -> None:
    address = 0
    words: dict[int, int] = {}
    for line in source.read_text(encoding="ascii").splitlines():
        text = line.split("//", 1)[0].strip()
        if not text:
            continue
        if text.startswith("@"):
            address = int(text[1:], 16)
            continue
        for token in text.split():
            words[address] = int(token, 16) & 0xFFFFFFFF
            address += 1

    selected = {addr: value for addr, value in words.items() if addr >= start_word}
    if not selected:
        raise ValueError(f"no words at or above 0x{start_word:x}")
    first = min(selected)
    if first != start_word:
        raise ValueError(f"first selected word is 0x{first:x}, expected 0x{start_word:x}")
    last = max(selected)
    payload = bytearray((last - first + 1) * 4)
    for addr, value in selected.items():
        offset = (addr - first) * 4
        payload[offset:offset + 4] = struct.pack("<I", value)
    destination.write_bytes(payload)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--start-word", type=lambda value: int(value, 0), default=0x800)
    args = parser.parse_args()
    extract(args.source, args.destination, args.start_word)
    print(f"wrote {args.destination} ({args.destination.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
