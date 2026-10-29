#!/usr/bin/env python3
"""Pack graph74 ingress/model sources and emit a bounded SD LBA manifest.

The output payload files are staging artifacts, not Git inputs.  They use the
same little-endian byte ordering as the readmemh simulation and are aligned to
the eight-sector AXI2SD command limit.  The manifest deliberately distinguishes
this reproducible contiguous layout from a real FAT image or board execution.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import zlib
from pathlib import Path

SECTOR = 512
COMMAND_SECTORS = 8
FEATURE_OFFSET = 0x00400000
RGB_OFFSET = 0x02400000
MODEL_OFFSET = 0x02800000
START_LBA = 0x1000
SPARSE_LINE = re.compile(r"^([0-9a-fA-F]{8})\s+([0-9a-fA-F]{32})$")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def crc32_bytes(data: bytes) -> int:
    return zlib.crc32(data) & 0xffffffff


def read_words(path: Path, digits: int) -> bytes:
    values = []
    for number, raw in enumerate(path.read_text(encoding="ascii").splitlines(), 1):
        value = raw.strip()
        if not value:
            continue
        if len(value) != digits or re.fullmatch(r"[0-9a-fA-F]+", value) is None:
            raise ValueError(f"{path}: line {number} is not {digits}-digit hex")
        values.append(int(value, 16).to_bytes(digits // 2, "little"))
    return b"".join(values)


def read_sparse_model(path: Path) -> tuple[bytes, int, int, int]:
    records: list[tuple[int, bytes]] = []
    for number, raw in enumerate(path.read_text(encoding="ascii").splitlines(), 1):
        value = raw.strip()
        if not value:
            continue
        match = SPARSE_LINE.fullmatch(value)
        if not match:
            raise ValueError(f"{path}: line {number} is not addr + 16-byte hex")
        records.append((int(match.group(1), 16), int(match.group(2), 16).to_bytes(16, "little")))
    if not records:
        raise ValueError(f"{path}: empty sparse model")
    first = min(address for address, _ in records)
    last = max(address + 16 for address, _ in records)
    packed_end = (last + SECTOR - 1) & ~(SECTOR - 1)
    image = bytearray(packed_end - first)
    for address, data in records:
        image[address - first:address - first + 16] = data
    return bytes(image), first, packed_end, len(records) * 16


def file_record(name: str, path: Path, c10_offset: int, lba: int,
                role: str, source: str, source_sha256: str) -> dict:
    data = path.read_bytes()
    if len(data) == 0 or len(data) % SECTOR:
        raise ValueError(f"{path}: payload length is not a nonzero sector multiple")
    sectors = len(data) // SECTOR
    commands = (sectors + COMMAND_SECTORS - 1) // COMMAND_SECTORS
    return {
        "fat_path": name,
        "role": role,
        "staged_file": str(path),
        "source": source,
        "source_sha256": source_sha256,
        "payload_sha256": sha256_bytes(data),
        "payload_crc32": f"0x{crc32_bytes(data):08x}",
        "c10_offset": f"0x{c10_offset:08x}",
        "cpu_uncached_destination": f"0x{0x90000000 + c10_offset:08x}",
        "ddr_local_destination": f"0x{0x10000000 + c10_offset:08x}",
        "bytes": len(data),
        "sectors": sectors,
        "lba_start": lba,
        "lba_end_exclusive": lba + sectors,
        "dma_commands": commands,
        "max_sectors_per_command": COMMAND_SECTORS,
        "alignment": SECTOR,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--golden-root", type=Path,
                        default=Path("A:/PDS-D750-c10-golden-inputs-20261028"))
    parser.add_argument("--staging-dir", type=Path,
                        default=Path("A:/PDS-D750-c10-payload-staging-20261029"))
    parser.add_argument("--manifest", type=Path,
                        default=Path("evidence/c10_ddr_payload_manifest_20261029_fat"))
    args = parser.parse_args()

    root = args.golden_root.resolve()
    staging = args.staging_dir.resolve()
    manifest_dir = args.manifest.resolve()
    staging.mkdir(parents=True, exist_ok=True)
    manifest_dir.mkdir(parents=True, exist_ok=True)

    ingress = root / "sim/deps/ingress"
    workload = root / "sim/deps/workload"
    feature_source = ingress / "feature.mem"
    rgb_source = ingress / "rgb.mem"
    model_source = workload / "connected_model.hex"

    feature = read_words(feature_source, 32)
    rgb = read_words(rgb_source, 6)
    model, model_first, model_end, model_populated = read_sparse_model(model_source)
    if feature != read_words(feature_source, 32) or rgb != read_words(rgb_source, 6):
        raise AssertionError("source changed during pack")
    if model_first != MODEL_OFFSET:
        raise ValueError(f"model starts at 0x{model_first:x}, expected 0x{MODEL_OFFSET:x}")

    feature_path = staging / "C10_GRAPH74_FEATURE.BIN"
    rgb_path = staging / "C10_GRAPH74_RGB.BIN"
    model_path = staging / "C10_GRAPH74_MODEL.BIN"
    feature_path.write_bytes(feature)
    rgb_path.write_bytes(rgb)
    model_path.write_bytes(model)

    lba = START_LBA
    records = []
    for name, path, offset, role, source, source_path in (
        ("C10/FEATURE.BIN", feature_path, FEATURE_OFFSET, "prepared_quantized_input", "ingress/feature.mem", feature_source),
        ("C10/RGB.BIN", rgb_path, RGB_OFFSET, "resized_rgb_ingress", "ingress/rgb.mem", rgb_source),
        ("C10/MODEL.BIN", model_path, MODEL_OFFSET, "camera_raw_weights_bias_dense", "workload/connected_model.hex", model_source),
    ):
        lba = (lba + COMMAND_SECTORS - 1) & ~(COMMAND_SECTORS - 1)
        record = file_record(name, path, offset, lba, role, source,
                             sha256_bytes(source_path.read_bytes()))
        records.append(record)
        lba = record["lba_end_exclusive"]

    manifest = {
        "schema": "c10-fat-payload-lba-crc-v1",
        "status": "STAGED_CONTIGUOUS_PAYLOAD_NO_FAT_IMAGE",
        "qualification": "SOURCE_PACKED_AND_CRC_CHECKED; no SD card, FAT mount, RTL, bitstream, or board claim",
        "generated_from": {
            "golden_root": str(root),
            "feature_source_sha256": sha256_bytes(feature_source.read_bytes()),
            "rgb_source_sha256": sha256_bytes(rgb_source.read_bytes()),
            "model_source_sha256": sha256_bytes(model_source.read_bytes()),
        },
        "packing_semantics": {
            "readmemh_word_bytes_little_endian": True,
            "model_sparse_holes_zero_filled": True,
            "model_first_offset": f"0x{model_first:08x}",
            "model_end_exclusive": f"0x{model_end:08x}",
            "model_populated_bytes": model_populated,
            "model_zero_fill_bytes": len(model) - model_populated,
        },
        "lba_policy": {
            "first_lba": START_LBA,
            "contiguous_file_layout": True,
            "eight_sector_alignment": True,
            "fat_allocation": "NOT_CREATED; lba values are reproducible placement inputs for a future FAT image",
        },
        "files": records,
        "runtime_contract": {
            "loader": "c10_payload_load_file(path, c10_offset, bytes, expected_crc32)",
            "destination": "0x90000000 + c10_offset",
            "chunk_limit": "8 sectors per sdio_read_to_ddr command",
            "required_before_mmio_submit": ["all file sizes verified", "CRC32 verified", "fence iorw", "C10 MMIO submit"],
        },
        "board_transport": {
            "status": "PENDING",
            "reason": "No verified FAT image has been created and no SD controller has executed this map on hardware.",
        },
        "reproduction": "python designs/v0.6.0-d750-175-camera-touch-integration/tools/build_c10_fat_payload_manifest.py --golden-root A:/PDS-D750-c10-golden-inputs-20261028 --staging-dir A:/PDS-D750-c10-payload-staging-20261029 --manifest evidence/c10_ddr_payload_manifest_20261029_fat",
    }
    (manifest_dir / "FAT_PAYLOAD_MANIFEST.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    sums = "\n".join(f"{record['payload_sha256']}  {record['staged_file']}" for record in records) + "\n"
    (manifest_dir / "PAYLOAD_SHA256SUMS").write_text(sums, encoding="ascii")
    (manifest_dir / "README_CN.md").write_text(
        "# C10 payload staging\n\n"
        "这是由 graph74 输入和稀疏模型生成的连续 SD 文件布局。\n"
        "它已完成来源哈希、little-endian 打包、长度、LBA 和 CRC 记录；尚未创建 FAT 镜像、挂载 SD 或进行实板传输，不能标记为板测 PASS。\n",
        encoding="utf-8")
    print(json.dumps({"status": manifest["status"], "files": len(records),
                      "total_bytes": sum(record["bytes"] for record in records),
                      "total_dma_commands": sum(record["dma_commands"] for record in records),
                      "output": str(manifest_dir / "FAT_PAYLOAD_MANIFEST.json")}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
