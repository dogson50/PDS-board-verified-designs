#!/usr/bin/env python3
"""Package a SRAM test with explicit zeroes below the fixed 0x2000 entry."""
import argparse
import hashlib
import json
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("firmware", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    blob = args.firmware.read_bytes()
    if not 0 < len(blob) <= 0xd000:
        parser.error("firmware exceeds the SRAM test region")
    args.output.mkdir(parents=True, exist_ok=False)
    image = bytes(0x2000) + blob
    path = args.output / "loader.bin"
    path.write_bytes(image)
    report = {"load_address": 0, "cpu_entry": "0x2000", "prefix_bytes": 8192,
              "reason": "Clear speculative fetch region through the real SRAM loader while CPU is held reset; no RTL or Flash/SD change",
              "original_firmware": str(args.firmware.resolve()),
              "original_sha256": hashlib.sha256(blob).hexdigest(),
              "loader_image_sha256": hashlib.sha256(image).hexdigest(),
              "loader_image_bytes": len(image), "board_test": "PENDING",
              "github_push_allowed": False}
    (args.output / "LOADER_IMAGE.json").write_text(json.dumps(report, indent=2)+"\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
