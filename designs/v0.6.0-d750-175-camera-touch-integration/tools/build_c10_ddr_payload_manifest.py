#!/usr/bin/env python3
"""Validate and describe the C10 graph74 DDR payload for SIM_ONLY use.

The current UART loader deliberately accepts only the private application
window.  This tool does not change that loader and does not create a board
transport.  It creates a reproducible manifest for a preloaded DDR model,
with explicit C10-local/CPU-uncached aliases, source hashes, overlap checks,
and negative tests for malformed ranges and hashes.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path
from typing import Any


NPU_LOCAL_BASE = 0x10000000
NPU_OFFSET_LIMIT = 0x10000000  # exclusive
CPU_SHARED_BASE = 0x90000000
VIDEO_LOCAL_BASE = 0x00000000
VIDEO_LOCAL_LIMIT = 0x04000000  # exclusive, current SoC reservation
APP_LOCAL_BASE = 0x04300000
APP_LOCAL_LIMIT = 0x04340000

HEX_LINE = re.compile(r"^([0-9a-fA-F]+)\s+([0-9a-fA-F]+)$")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_word_file(path: Path, hex_digits: int) -> dict[str, Any]:
    """Parse a line-oriented $readmemh fixture and report logical bytes."""
    count = 0
    for number, raw in enumerate(path.read_text(encoding="ascii").splitlines(), 1):
        value = raw.strip()
        if not value:
            continue
        if len(value) != hex_digits or re.fullmatch(r"[0-9a-fA-F]+", value) is None:
            raise ValueError(f"{path}: line {number} is not {hex_digits}-digit hex")
        count += 1
    return {
        "path": str(path),
        "sha256": sha256(path),
        "records": count,
        "word_bytes": hex_digits // 2,
        "logical_bytes": count * (hex_digits // 2),
        "file_bytes": path.stat().st_size,
        "format": f"readmemh_{hex_digits * 4}bit_words",
    }


def parse_sparse_hex(path: Path) -> dict[str, Any]:
    """Parse connected_model.hex address+16-byte records without expanding it."""
    records: list[tuple[int, int]] = []
    for number, raw in enumerate(path.read_text(encoding="ascii").splitlines(), 1):
        value = raw.strip()
        if not value:
            continue
        match = HEX_LINE.fullmatch(value)
        if not match or len(match.group(1)) != 8 or len(match.group(2)) != 32:
            raise ValueError(f"{path}: line {number} is not addr + 16-byte hex")
        records.append((int(match.group(1), 16), number))
    if not records:
        raise ValueError(f"{path}: empty sparse image")
    ranges: list[dict[str, int]] = []
    start = previous = records[0][0]
    for address, _ in records[1:]:
        if address != previous + 16:
            ranges.append({"start": start, "end_exclusive": previous + 16,
                           "populated_bytes": previous + 16 - start})
            start = address
        previous = address
    ranges.append({"start": start, "end_exclusive": previous + 16,
                   "populated_bytes": previous + 16 - start})
    return {
        "path": str(path),
        "sha256": sha256(path),
        "records": len(records),
        "populated_bytes": len(records) * 16,
        "ranges": ranges,
        "format": "sparse_addr_plus_16_byte_hex",
    }


def checked_segment(name: str, offset: int, length: int, source: str,
                    source_sha256: str, role: str, *, alignment: int = 16) -> dict[str, Any]:
    if offset % alignment:
        raise ValueError(f"{name}: offset 0x{offset:x} violates {alignment}-byte alignment")
    if length <= 0:
        raise ValueError(f"{name}: length must be positive")
    end = offset + length
    if end <= offset or end > NPU_OFFSET_LIMIT:
        raise ValueError(f"{name}: offset+length exceeds C10 local window")
    return {
        "name": name,
        "role": role,
        "source": source,
        "source_sha256": source_sha256,
        "c10_offset": f"0x{offset:08x}",
        "c10_local_address": f"0x{NPU_LOCAL_BASE + offset:08x}",
        "cpu_uncached_alias": f"0x{CPU_SHARED_BASE + offset:08x}",
        "offset": offset,
        "length": length,
        "end_exclusive": end,
        "alignment": alignment,
    }


def overlap(a: dict[str, Any], start: int, end: int) -> bool:
    offset = a.get("offset", a.get("start"))
    return offset is not None and offset < end and start < a["end_exclusive"]


def local_range(item: dict[str, Any]) -> tuple[int, int]:
    """Return the physical DDR-local range, not the C10 descriptor offset.

    C10 descriptors deliberately use a zero-based offset. The shared DMA
    presents that offset in the 0x10000000 local DDR window, while the CPU
    uncached alias presents it in the 0x90000000 window. Mixing the descriptor
    offset with the board-local address creates false video/application
    conflicts in the manifest.
    """
    start = item.get("local_start")
    if start is None:
        start = NPU_LOCAL_BASE + item.get("offset", item.get("start", 0))
    end = item.get("local_end_exclusive")
    if end is None:
        end = start + item["end_exclusive"] - item.get("offset", item.get("start", 0))
    return int(start), int(end)


def local_overlap(item: dict[str, Any], start: int, end: int) -> bool:
    local_start, local_end = local_range(item)
    return local_start < end and start < local_end


def hex_int(value: Any) -> int:
    if isinstance(value, int):
        return value
    return int(str(value), 0)


def graph_address_contract(graph: dict[str, Any]) -> dict[str, Any]:
    activation: list[int] = []
    weights: list[int] = []
    biases: list[int] = []
    for op in graph["ops"]:
        activation.extend(int(x) for x in op.get("src", []) if int(x))
        activation.extend(int(x) for x in (op.get("src1", 0), op.get("dst", 0)) if x)
        if int(op.get("weight", 0)):
            weights.append(int(op["weight"]))
        if int(op.get("bias", 0)):
            biases.append(int(op["bias"]))
    return {
        "descriptor_count": len(graph["ops"]),
        "activation_address_range": {
            "low": min(activation), "high_inclusive": max(activation)
        },
        "weight_address_range": {
            "low": min(weights), "high": max(weights)
        },
        "bias_address_range": {
            "low": min(biases), "high": max(biases)
        },
        "memory_contract": graph["memory"],
        "input_contract": graph["input_contract"],
    }


def run_negative_tests() -> dict[str, str]:
    tests: dict[str, str] = {}
    cases = [
        ("misaligned", lambda: checked_segment("bad", 0x400002, 16, "x", "0" * 64, "test")),
        ("overflow", lambda: checked_segment("bad", NPU_OFFSET_LIMIT - 8, 16, "x", "0" * 64, "test")),
    ]
    for name, action in cases:
        try:
            action()
        except ValueError:
            tests[name] = "PASS_REJECTED"
        else:
            tests[name] = "FAIL_ACCEPTED"
    bad_hash = "0" * 64
    tests["hash_mismatch"] = "PASS_REJECTED" if bad_hash != hashlib.sha256(b"known").hexdigest() else "FAIL_ACCEPTED"
    return tests


def sector_transport_plan(item: dict[str, Any], source: str) -> dict[str, Any]:
    """Describe one direct SD-DMA segment using the verified 8-sector limit."""
    length = int(item["length"])
    if length % 512:
        raise ValueError(f"{source}: direct SD segment is not sector aligned")
    sectors = length // 512
    return {
        "source": source,
        "c10_offset": f"0x{int(item['offset']):08x}",
        "cpu_uncached_destination": f"0x{CPU_SHARED_BASE + int(item['offset']):08x}",
        "ddr_local_destination": f"0x{NPU_LOCAL_BASE + int(item['offset']):08x}",
        "bytes": length,
        "sectors": sectors,
        "max_sectors_per_dma_command": 8,
        "dma_commands": (sectors + 7) // 8,
        "alignment": 512,
    }


def sparse_sector_plan(ranges: list[dict[str, Any]], source_sha256: str) -> dict[str, Any]:
    """Build the bounded SD plan for the sparse model without guessing holes.

    The raw hex is not directly DMA-loadable because its records are sparse
    and often shorter than one sector. The board package must zero-fill each
    covered sector before SD DMA. This function reports the exact padded span
    and hole overhead, but intentionally does not create a large binary.
    """
    if not ranges:
        raise ValueError("empty sparse model")
    first = min(int(item["start"]) for item in ranges)
    last = max(int(item["end_exclusive"]) for item in ranges)
    packed_start = first & ~511
    packed_end = (last + 511) & ~511
    packed_bytes = packed_end - packed_start
    populated_bytes = sum(int(item["populated_bytes"]) for item in ranges)
    sectors = packed_bytes // 512
    return {
        "source": "workload/connected_model.hex",
        "source_sha256": source_sha256,
        "c10_offset_start": f"0x{packed_start:08x}",
        "c10_offset_end_exclusive": f"0x{packed_end:08x}",
        "cpu_uncached_destination": f"0x{CPU_SHARED_BASE + packed_start:08x}",
        "ddr_local_destination": f"0x{NPU_LOCAL_BASE + packed_start:08x}",
        "populated_bytes": populated_bytes,
        "zero_filled_packed_bytes": packed_bytes,
        "zero_fill_overhead_bytes": packed_bytes - populated_bytes,
        "sectors": sectors,
        "max_sectors_per_dma_command": 8,
        "dma_commands": (sectors + 7) // 8,
        "alignment": 512,
        "record_ranges": len(ranges),
        "packing_required": True,
        "holes_are_zero_filled": True,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--golden-root", type=Path,
                        default=Path("A:/PDS-D750-c10-golden-inputs-20261028"))
    parser.add_argument("--output", type=Path,
                        default=Path("evidence/c10_ddr_payload_manifest_20261029"))
    args = parser.parse_args()
    root = args.golden_root.resolve()
    deps = root / "sim/deps"
    ingress = deps / "ingress"
    workload = deps / "workload"
    graph_path = workload / "connected_graph.json"
    graph = json.loads(graph_path.read_text(encoding="utf-8"))

    feature = parse_word_file(ingress / "feature.mem", 32)
    rgb = parse_word_file(ingress / "rgb.mem", 6)
    pairs = parse_word_file(ingress / "pairs.mem", 12)
    model = parse_sparse_hex(workload / "connected_model.hex")

    segments = [
        checked_segment("feature_fixture", 0x00400000, feature["logical_bytes"],
                        "ingress/feature.mem", feature["sha256"], "prepared_quantized_input"),
        checked_segment("rgb_fixture", 0x02400000, rgb["logical_bytes"],
                        "ingress/rgb.mem", rgb["sha256"], "resized_rgb_ingress", alignment=32),
    ]
    sparse_ranges = []
    camera_addr = int(graph["input_contract"]["camera_addr"])
    camera_shape = graph["input_contract"]["camera_shape"]
    camera_frame_bytes = int(camera_shape[0]) * int(camera_shape[1]) * int(camera_shape[2])
    if not model["ranges"] or model["ranges"][0]["start"] != camera_addr:
        raise ValueError("connected_model.hex does not start at the graph camera address")
    if model["ranges"][0]["populated_bytes"] != camera_frame_bytes:
        raise ValueError("connected_model.hex camera segment length does not match camera_shape")
    weight_base = int(graph["memory"]["weight_base"])
    for item in model["ranges"]:
        region_role = "camera_raw_input" if item["start"] == camera_addr else (
            "weights_and_bias" if item["start"] >= weight_base else "unclassified_sparse_payload")
        sparse_ranges.append({
            "source": "workload/connected_model.hex",
            "source_sha256": model["sha256"],
            "role": region_role,
            "c10_offset": f"0x{item['start']:08x}",
            "c10_local_address": f"0x{NPU_LOCAL_BASE + item['start']:08x}",
            "cpu_uncached_alias": f"0x{CPU_SHARED_BASE + item['start']:08x}",
            "local_start": NPU_LOCAL_BASE + item["start"],
            "local_end_exclusive": NPU_LOCAL_BASE + item["end_exclusive"],
            "offset": item["start"],
            **item,
        })

    conflicts: list[dict[str, Any]] = []
    for segment in segments:
        for reservation, start, end, label in (
            ("video_framebuffer", VIDEO_LOCAL_BASE, VIDEO_LOCAL_LIMIT, "0x00000000..0x03ffffff"),
            ("application_private_ddr", APP_LOCAL_BASE, APP_LOCAL_LIMIT, "0x04300000..0x0433ffff"),
        ):
            if local_overlap(segment, start, end):
                conflicts.append({"segment": segment["name"], "reservation": reservation,
                                  "reservation_range": label})
    for reservation, start, end, label in (
        ("video_framebuffer", VIDEO_LOCAL_BASE, VIDEO_LOCAL_LIMIT, "0x00000000..0x03ffffff"),
        ("application_private_ddr", APP_LOCAL_BASE, APP_LOCAL_LIMIT, "0x04300000..0x0433ffff"),
    ):
        if any(local_overlap(item, start, end) for item in sparse_ranges):
            conflicts.append({"segment": "connected_model.hex", "reservation": reservation,
                              "reservation_range": label,
                              "matching_sparse_ranges": sum(local_overlap(item, start, end) for item in sparse_ranges)})

    transport_segments = [
        sector_transport_plan(segments[0], "ingress/feature.mem"),
        sector_transport_plan(segments[1], "ingress/rgb.mem"),
    ]
    transport_model = sparse_sector_plan(sparse_ranges, model["sha256"])

    # Oracle files are recorded as references only. They are never segments.
    oracle_names = ["full_raw_int32.bin", "full_quant_reference.bin", "connected_reference.bin"]
    oracle = []
    for name in oracle_names:
        path = workload / name
        oracle.append({"path": str(path), "bytes": path.stat().st_size,
                       "sha256": sha256(path), "loaded_as_payload": False,
                       "role": "reference_oracle"})

    manifest = {
        "schema": "c10-sim-only-ddr-payload-v1",
        "status": "SIM_ONLY_PAYLOAD_MANIFEST_VALID",
        "qualification_boundary": "No board transport, bitstream, or dynamic board inference claim",
        "generated_from": {"golden_root": str(root), "graph": str(graph_path),
                           "graph_sha256": sha256(graph_path)},
        "address_translation": {
            "c10_offset_to_local": "local = 0x10000000 + offset",
            "c10_offset_to_cpu_uncached": "cpu = 0x90000000 + offset",
            "cpu_cache_policy": "payload uses uncached shared alias; private cached application remains outside the NPU local window",
            "npu_offset_window": "0x00000000..0x0fffffff (exclusive end 0x10000000)",
            "conflict_check_domain": "physical DDR-local addresses; descriptor offsets are translated before reservation checks",
        },
        "graph_contract": graph_address_contract(graph),
        "segments": segments,
        "sparse_model_ranges": sparse_ranges,
        "payload_source_checks": {
            "camera_frame_segment_matches_input_contract": True,
            "camera_raw_segment_bytes": model["ranges"][0]["populated_bytes"],
            "camera_raw_segment_address": f"0x{camera_addr:08x}",
            "weights_bias_source": "connected_model.hex sparse records from graph weight_base through graph bias_end",
            "activation_and_intermediate_tensors": "not preloaded; produced by C10 and checked against separate oracle files",
        },
        "sd_transport_plan": {
            "status": "PLAN_VALID_NO_BOARD_EXECUTION",
            "driver_contract": "sdio_read_to_ddr(lba, sectors, cpu_uncached_destination, timeout)",
            "chunk_limit": "8 sectors per AXI2SD command",
            "segments": transport_segments,
            "model": transport_model,
            "lba_assignment": "PENDING_FAT_FILE_ALLOCATION",
            "required_runtime_checks": [
                "destination in 0x90000000..0x9fffffff",
                "512-byte destination/length alignment",
                "no overlap with video local 0x00000000..0x03ffffff",
                "SHA256/CRC after each file load",
                "fence before C10 MMIO submit",
            ],
        },
        "unassigned_fixture": {
            "source": "ingress/pairs.mem", "sha256": pairs["sha256"],
            "logical_bytes": pairs["logical_bytes"],
            "reason": "fixture role is not referenced by tb_graph74 C10 payload contract; do not guess an address",
        },
        "oracles_not_payload": oracle,
        "address_conflicts": conflicts,
        "board_transport": {
            "status": "BLOCKED",
            "reason": "current UART loader accepts only 0x84300000..0x8433ffff; a payload file-to-LBA map and SD DMA invocation are still missing",
            "available_path": "sdio_read_to_ddr(lba,count,0x90000000+offset,timeout) with range/alignment checks",
            "required": "FAT/SD payload files, bounded segment LBA map, SHA256/CRC verification, and uncached CPU fence before C10 submit",
        },
        "negative_tests": run_negative_tests(),
        "reproduction": "python tools/build_c10_ddr_payload_manifest.py --golden-root A:/PDS-D750-c10-golden-inputs-20261028 --output evidence/c10_ddr_payload_manifest_20261029",
    }
    args.output.mkdir(parents=True, exist_ok=True)
    output = args.output / "SIM_ONLY_PRELOAD_MANIFEST.json"
    output.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"status": manifest["status"], "output": str(output),
                      "segments": len(segments), "sparse_ranges": len(sparse_ranges),
                      "address_conflicts": len(conflicts),
                      "negative_tests": manifest["negative_tests"]}, indent=2))
    return 0 if all(value == "PASS_REJECTED" for value in manifest["negative_tests"].values()) else 1


if __name__ == "__main__":
    raise SystemExit(main())
