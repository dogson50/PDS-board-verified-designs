#!/usr/bin/env python3
"""Verify the checked-in YuNet file without OpenCV, NumPy, or ONNX Runtime."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path


HERE = Path(__file__).resolve().parent
DEFAULT_MODEL = HERE / "models" / "face_detection_yunet_2023mar.onnx"
DEFAULT_METADATA = HERE / "models" / "MODEL.json"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=DEFAULT_MODEL)
    parser.add_argument("--metadata", type=Path, default=DEFAULT_METADATA)
    args = parser.parse_args()
    if not args.model.is_file():
        raise SystemExit(f"model not found: {args.model}")
    if not args.metadata.is_file():
        raise SystemExit(f"metadata not found: {args.metadata}")

    metadata = json.loads(args.metadata.read_text(encoding="utf-8"))
    actual_bytes = args.model.stat().st_size
    actual_sha256 = sha256(args.model)
    expected_bytes = int(metadata["bytes"])
    expected_sha256 = str(metadata["sha256"]).lower()
    result = {
        "status": "PASS" if (actual_bytes == expected_bytes and actual_sha256 == expected_sha256) else "FAIL",
        "model": str(args.model.resolve()),
        "bytes": actual_bytes,
        "expected_bytes": expected_bytes,
        "sha256": actual_sha256,
        "expected_sha256": expected_sha256,
        "source": metadata.get("source"),
        "license": metadata.get("license"),
    }
    print(json.dumps(result, indent=2, ensure_ascii=False))
    return 0 if result["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
