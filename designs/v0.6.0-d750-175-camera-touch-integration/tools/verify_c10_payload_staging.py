#!/usr/bin/env python3
"""Verify staged C10 payload bytes against the generated LBA/CRC manifest.

This validates the reproducible host-side package only. It does not claim FAT
mount, SD controller execution, FPGA DDR visibility, or board inference.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import zlib
from pathlib import Path


SECTOR = 512
COMMAND_SECTORS = 8


def digest(path: Path) -> str:
    hasher = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            hasher.update(chunk)
    return hasher.hexdigest()


def crc32(path: Path) -> str:
    value = 0
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            value = zlib.crc32(chunk, value)
    return f"0x{value & 0xFFFFFFFF:08x}"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path,
                        default=Path("evidence/c10_ddr_payload_manifest_20261029_fat/FAT_PAYLOAD_MANIFEST.json"))
    parser.add_argument("--staging-dir", type=Path,
                        default=Path("A:/PDS-D750-c10-payload-staging-20261029"))
    parser.add_argument("--golden-root", type=Path,
                        default=Path("A:/PDS-D750-c10-golden-inputs-20261028"))
    parser.add_argument("--output", type=Path,
                        default=Path("evidence/c10_ddr_payload_manifest_20261029_fat/STAGING_VERIFY_RESULT.json"))
    args = parser.parse_args()

    manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
    checks: list[dict[str, object]] = []
    failures: list[str] = []
    previous_end = None
    source_root = args.golden_root.resolve()

    source_paths = {
        "ingress/feature.mem": source_root / "sim/deps/ingress/feature.mem",
        "ingress/rgb.mem": source_root / "sim/deps/ingress/rgb.mem",
        "workload/connected_model.hex": source_root / "sim/deps/workload/connected_model.hex",
    }
    for relative, expected in manifest["generated_from"].items():
        source = {
            "feature_source_sha256": "ingress/feature.mem",
            "rgb_source_sha256": "ingress/rgb.mem",
            "model_source_sha256": "workload/connected_model.hex",
        }.get(relative)
        if source is None:
            continue
        path = source_paths[source]
        actual = digest(path) if path.is_file() else "MISSING"
        ok = actual == expected
        checks.append({"check": f"source:{source}", "expected": expected, "actual": actual, "pass": ok})
        if not ok:
            failures.append(f"source hash mismatch: {source}")

    for record in manifest["files"]:
        staged = args.staging_dir / Path(record["staged_file"]).name
        size = staged.stat().st_size if staged.is_file() else -1
        sha = digest(staged) if staged.is_file() else "MISSING"
        crc = crc32(staged) if staged.is_file() else "MISSING"
        lba = int(record["lba_start"])
        end = int(record["lba_end_exclusive"])
        offset = int(record["c10_offset"], 16)
        expected_alias = int(record["cpu_uncached_destination"], 16)
        ok = all((
            staged.is_file(),
            size == int(record["bytes"]),
            sha == record["payload_sha256"],
            crc == record["payload_crc32"],
            size > 0 and size % SECTOR == 0,
            lba % COMMAND_SECTORS == 0,
            previous_end is None or lba == previous_end,
            expected_alias == 0x90000000 + offset,
            end - lba == size // SECTOR,
            int(record["dma_commands"]) == (size // SECTOR + COMMAND_SECTORS - 1) // COMMAND_SECTORS,
        ))
        checks.append({
            "check": record["fat_path"],
            "staged_file": str(staged),
            "bytes": size,
            "sha256": sha,
            "crc32": crc,
            "lba_start": lba,
            "lba_end_exclusive": end,
            "pass": ok,
        })
        if not ok:
            failures.append(f"payload mismatch: {record['fat_path']}")
        previous_end = end

    result = {
        "schema": "c10-payload-staging-verify-v1",
        "status": "PASS_STAGING_ONLY" if not failures else "FAIL_STAGING",
        "qualification": "HOST_BYTES_SHA256_CRC_LBA_ALIGNMENT_ONLY; no FAT, SD, RTL, bitstream, or board claim",
        "manifest": str(args.manifest),
        "staging_dir": str(args.staging_dir),
        "checks": checks,
        "failures": failures,
        "board_transport": "PENDING",
        "reproduction": "py -3 designs/v0.6.0-d750-175-camera-touch-integration/tools/verify_c10_payload_staging.py",
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2))
    return 0 if not failures else 1


if __name__ == "__main__":
    raise SystemExit(main())
