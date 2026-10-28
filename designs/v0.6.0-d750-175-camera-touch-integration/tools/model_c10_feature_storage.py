#!/usr/bin/env python3
"""Derive feature-window capacity and DDR spill costs from graph74 and RTL constants."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
from pathlib import Path


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_graph(path: Path) -> list[dict[str, int]]:
    text = path.read_text(encoding="utf-8")
    match = re.search(r"p125_graph74\[74\]\[22\]=\{(.*?)\};", text, re.S)
    if not match:
        raise ValueError("graph74 table not found")
    rows = re.findall(r"\{([^{}]+)\}", match.group(1))
    if len(rows) != 74:
        raise ValueError(f"expected 74 descriptors, got {len(rows)}")
    result = []
    for index, row in enumerate(rows):
        words = [int(item.strip().rstrip("u"), 0) for item in row.split(",")]
        if len(words) != 22:
            raise ValueError(f"descriptor {index} has {len(words)} words")
        result.append({
            "op": index, "kind": words[0], "h": words[1], "w": words[2],
            "src_h": words[3], "src_w": words[4], "cin": words[5],
            "cout": words[6], "kernel": words[7], "stride": words[8],
        })
    return result


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--graph", type=Path, required=True)
    ap.add_argument("--rtl", type=Path, required=True)
    ap.add_argument("--report", type=Path, required=True)
    args = ap.parse_args()
    graph = parse_graph(args.graph)
    rtl = args.rtl.read_text(encoding="utf-8")
    checks = {
        "feature_pool_declaration": "logic[127:0]mem[0:1919]" in rtl,
        "feature_pool_four_banks": "for(genvar b=0;b<4;b++)begin:bank" in rtl,
        "feature_pool_sync_read": "if(re[b])q[b]<=mem[ra[b]]" in rtl,
        "feature_pool_phase_owner": "wire[1:0]owner=phase" in rtl,
        "feature_pool_collision_guard": "s_we[c][b]&&s_re[c][b]&&s_wa[c][b]==s_ra[c][b]" in rtl,
    }
    jobs = []
    for desc in graph:
        if desc["kind"] not in (1, 4) or desc["cin"] < 16:
            continue
        groups = desc["cin"] // 16
        row_words = desc["src_w"] * groups
        slots = 2 if row_words > 640 else 3
        depth = slots * row_words
        source_bytes = desc["src_h"] * desc["src_w"] * desc["cin"]
        beats = math.ceil(source_bytes / 16)
        kernel_reads = desc["kernel"] * desc["kernel"] if desc["kind"] == 1 else 1
        jobs.append({
            **desc, "groups": groups, "row_words": row_words,
            "slot_count": slots, "required_words_per_bank": depth,
            "source_bytes": source_bytes, "source_beats": beats,
            "direct_stream_read_amplification": kernel_reads,
            "one_slot_spill_extra_bytes": math.ceil(source_bytes / slots) * 2,
            "one_slot_spill_extra_beats": math.ceil(math.ceil(source_bytes / slots) * 2 / 16),
        })
    max_job = max(jobs, key=lambda item: item["required_words_per_bank"])
    feature_words_per_bank = 1920
    feature_bytes = feature_words_per_bank * 4 * 16
    total_source_bytes = sum(item["source_bytes"] for item in jobs if item["kind"] == 1)
    total_spill_bytes = sum(item["one_slot_spill_extra_bytes"] for item in jobs if item["kind"] == 1)
    total_direct_extra = sum(item["source_bytes"] * (item["direct_stream_read_amplification"] - 1)
                             for item in jobs if item["kind"] == 1)
    report = {
        "kind": "C10_FEATURE_STORAGE_CAPACITY_AND_SPILL_MODEL",
        "status": "SCREEN_COMPLETE_NO_RTL_INTEGRATION",
        "sources": {
            "graph74": str(args.graph), "graph74_sha256": sha256(args.graph),
            "fabric_rtl": str(args.rtl), "fabric_rtl_sha256": sha256(args.rtl),
        },
        "contract": {
            "physical_banks": 4, "words_per_bank": feature_words_per_bank,
            "bits_per_word": 128, "bytes_total": feature_bytes,
            "drm36k_capacity_equivalent": feature_bytes * 8 / 36000,
            "read_ports_per_bank": 1, "write_ports_per_bank": 1,
            "read_latency_cycles": 1, "read_during_write": "forbidden_by_protocol_guard",
            "phase_clients": {"0": "prefix_shared", "1": "graph74_job_conv_or_upsample", "2": "raster_reader"},
        },
        "checks": checks,
        "graph74_window_jobs": len(jobs),
        "max_job": max_job,
        "phase_window_lower_bounds_words_per_bank": {
            "prefix_window1": 160,
            "job_context1": max_job["required_words_per_bank"],
            "raster_reader_external": 640,
        },
        "lifetime_and_capacity": {
            "max_live_job_words_per_bank": max_job["required_words_per_bank"],
            "current_pool_words_per_bank": feature_words_per_bank,
            "trim_possible_without_spill": max_job["required_words_per_bank"] < feature_words_per_bank,
            "physical_bank_removal_without_semantic_change": 0,
            "reason": "op37/op42 require two four-row slots at row_words=960, i.e. 1920 words/bank; 4-bank 1R1W mapping is required for four lane positions",
        },
        "bandwidth_model": {
            "conv_source_bytes_all_graph74": total_source_bytes,
            "one_slot_spill_extra_bytes_all_conv": total_spill_bytes,
            "one_slot_spill_extra_axi128_beats_all_conv": math.ceil(total_spill_bytes / 16),
            "direct_ddr_window_extra_bytes_all_conv": total_direct_extra,
            "existing_endpoint_nominal_axi": {"ar": 42172, "aw": 18404, "b": 18404},
            "concurrent_video_note": "B044/HDMI share the same DDR owner; these extra bursts are additive and need a real arbiter trace before P&R",
        },
        "candidates": {
            "low_risk_local_window": {
                "status": "REJECTED_NO_WHOLE_SOC_DRM_GAIN",
                "mechanism": "phase-specific depth trim while retaining 4-bank 1R1W",
                "measured_capacity_gain": 0,
                "reject_reason": "shared pool must fit the 1920-word/bank context1 peak",
            },
            "ddr_backed_ping_pong": {
                "status": "REJECTED_BEFORE_RTL",
                "mechanism": "spill one or more row slots to shared DDR with Fence/ACK",
                "expected_pool_release_upper_bound_drm": feature_bytes * 8 / 36000,
                "extra_ddr_bytes_model": total_spill_bytes,
                "reject_reason": "one-slot spill cannot release 20 DRM; full removal would multiply window reads and requires a new bandwidth/arbiter contract",
            },
        },
        "decision": "Do not modify feature/SPPF RTL or start P&R from this screen; preserve the existing full74 contract and investigate a larger independent storage object instead.",
    }
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
