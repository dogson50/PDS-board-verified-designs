#!/usr/bin/env python3
"""Create a reproducible C10 storage and runtime architecture audit.

This report joins measured synthesis mapping, the conservative graph74 lifetime
screen, and the RTL phase/Fence contract. It is an architecture decision aid;
it does not claim P&R, timing, bitstream, or board qualification.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def text(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def has(source: str, pattern: str) -> bool:
    return re.search(pattern, source, re.MULTILINE | re.DOTALL) is not None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mapping", type=Path)
    parser.add_argument("--lifetime", type=Path)
    parser.add_argument("--rtl-root", type=Path)
    parser.add_argument("--service", type=Path)
    parser.add_argument("--tb", type=Path)
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()

    design = Path(__file__).resolve().parents[1]
    repo = design.parents[1]
    mapping_path = (args.mapping or design / "evidence/C10_RAM_MAPPING_ATTRIBUTION_20261028.json").resolve()
    lifetime_path = (args.lifetime or design / "evidence/C10_STORAGE_LIFETIME_20261028.json").resolve()
    rtl_root = (args.rtl_root or repo / "third_party/p125-npu/rtl/p125_npu_c10_20261028").resolve()
    service_path = (args.service or design / "software/npu_service.c").resolve()
    tb_path = (args.tb or repo / "third_party/p125-npu/sim/latest_c10/rtl_support/tb_graph74.sv").resolve()

    mapping = json.loads(mapping_path.read_text(encoding="utf-8"))
    lifetime = json.loads(lifetime_path.read_text(encoding="utf-8"))
    fabric_path = rtl_root / "p125_graph74_fabric.sv"
    frontend_path = rtl_root / "p125_graph74_frontend.sv"
    packet_path = rtl_root / "p125_packet_merge.sv"
    fabric = text(fabric_path)
    frontend = text(frontend_path)
    packet = text(packet_path)
    tb = text(tb_path)
    service = text(service_path)

    phase_contract = {
        "queue_phase_expression": has(fabric, r"wire\[1:0\]queue_phase=chain_mode\?2'd2:\(op1_visible\?2'd1:2'd0\)"),
        "packet_disabled_during_op1": has(fabric, r"wire queue_enabled=queue_phase!=1")
            and has(fabric, r"wire queue_rst_n=rst_n&&queue_enabled"),
        "pool_empty_required_on_phase_change": has(fabric, r"if\(queue_phase_q!=queue_phase&&!pool_empty\)queue_pool_error<=1"),
        "prefix_and_chain_are_mutually_selected": has(fabric, r"assign chain_packet_valid=chain_mode&&queue_enabled&&pool_m_valid")
            and has(fabric, r"assign prefix_packet_valid=!chain_mode&&queue_enabled&&pool_m_valid"),
        "packet_merge_has_fence": has(packet, r"assign m_fence=!active")
            and has(packet, r"finished\|~active_mask"),
        "packet_payload_has_explicit_external_pages": has(packet, r"All four external B pages already contain1024 payload words"),
        "weight_packet_phase_overlay_already_in_formal_rtl": has(frontend, r"for\(genvar p=4;p<PAGES;p\+\+\).*?phase_payload")
            and has(frontend, r"wire queue_write=packet_phase&&packet_we\[p-5\]")
            and has(frontend, r"wire weight_write=write_weight&&weight_wa\[13:10\]==p"),
        "frontend_has_disjoint_context_bases": has(frontend, r"localparam A1_BASE=64")
            and has(frontend, r"context0\[0,32\), context1\[32,96\)"),
        "frontend_checks_native_read_write_alias": has(frontend, r"Native physical A read/write alias"),
        "tb_checks_prefetch_drain_and_fence": has(tb, r"prefetch enabled before exact weight/bias drain")
            and has(tb, r"producer B Fence"),
        "tb_checks_packet_order_and_phase_reset": has(tb, r"packet phase reset discarded pending logical packets")
            and has(tb, r"external packet output changed while stalled queue"),
    }
    phase_contract["all_static_guards_present"] = all(phase_contract.values())

    # The service currently programs the C10 endpoint, but the graph payloads
    # are not software-owned buffers yet. Keep this distinction explicit.
    runtime_contract = {
        "graph74_descriptor_loop": has(service, r"index\s*=\s*2u;\s*index\s*<\s*74u"),
        "mmio_ordering_fences": service.count("fence iorw, iorw") >= 3,
        "irq_clear_and_eoi": has(service, r"SOC_IRQ_CLEAR\s*=\s*SOC_IRQ_NPU")
            and has(service, r"SOC_IRQ_EOI\s*=\s*1u"),
        "timeout_guard": has(service, r"C10_TIMEOUT_CYCLES"),
        "software_ddr_payload_loader": has(service, r"0x8[0-9a-fA-F]{7}u")
            or has(service, r"DDR|tensor|weight|bias|input",),
        "cache_maintenance_api": has(service, r"cache|flush|invalidate|cbo",),
    }
    # The broad tokens above include comments and names. Report exact evidence
    # separately so a future implementation cannot hide behind a comment.
    runtime_contract["software_ddr_payload_loader_exact"] = has(
        service, r"volatile\s+uint(?:32|8)_t\s*\*[^;]*(?:0x8[0-9a-fA-F]{7}|DDR|tensor|weight|bias|input)"
    )
    runtime_contract["cache_maintenance_api_exact"] = has(
        service, r"\b(?:cache_flush|cache_invalidate|cbo\.flush|cbo\.clean|dcache|l2_maintenance)\b"
    )
    runtime_contract["software_owns_real_payload"] = runtime_contract["software_ddr_payload_loader_exact"]
    runtime_contract["cache_dma_coherency_proven"] = runtime_contract["cache_maintenance_api_exact"]
    runtime_contract["status"] = "MMIO_DESCRIPTOR_CONTRACT_ONLY" if not (
        runtime_contract["software_owns_real_payload"] and runtime_contract["cache_dma_coherency_proven"]
    ) else "SOFTWARE_PAYLOAD_AND_CACHE_CONTRACT_PRESENT"

    budgets = {
        "baseline_post_pack": {
            "drm36k": mapping["baseline"]["resources"]["GTP_DRM36K_E1"],
            "drm18k": mapping["baseline"]["resources"]["GTP_DRM18K_E1"],
            "drm_equivalent": 410.0,
            "lut": 107620,
            "lutram": 13396,
        },
        "abankhybrid2_post_pack": {
            "drm36k": mapping["hybrid"]["resources"]["GTP_DRM36K_E1"],
            "drm18k": mapping["hybrid"]["resources"]["GTP_DRM18K_E1"],
            "drm_equivalent": 408.5,
            "lut": 115420,
            "lutram": 18740,
        },
        "compensation": mapping["instance_attribution"],
        "independent_storage_lower_bounds": [
            {"module": "runtime.paired_weight_pages", "naive_36k_lower_bound": 29, "status": "existing_formal_storage"},
            {"module": "runtime.shared_weight_pages", "naive_36k_lower_bound": 36, "status": "already_phase_shared_with_packet_pages"},
            {"module": "runtime.A_bank", "naive_36k_lower_bound": 32, "status": "hybrid_screen_rejected"},
            {"module": "feature_storage_pool", "naive_36k_lower_bound": 27, "status": "largest_unmodified_reuse_target"},
            {"module": "upper_sppf_storage_pool", "naive_36k_lower_bound": 32, "status": "already_phase_reused_but_physically_present"},
            {"module": "mirror_storage_pool.payload", "naive_36k_lower_bound": 18, "status": "independent_canonical_payload"},
            {"module": "retirement_storage_pool", "naive_36k_lower_bound": 6, "status": "small_timing_sensitive_pool"},
        ],
    }

    large_buffers = sorted(
        (item for item in lifetime["buffer_lifetimes"] if item["bytes"] >= 409600),
        key=lambda item: (-item["bytes"], item["producer_op"]),
    )[:20]
    candidates = {
        "existing_weight_packet_phase_overlay": {
            "status": "ALREADY_PRESENT_IN_FORMAL_RTL",
            "evidence": "p125_graph74_frontend.sv shared_weight_pages and p125_graph74_fabric.sv queue_phase/pool_empty/Fence",
            "measured_new_drm": "none_claimed",
            "reason_not_a_new_candidate": "The current C10 already multiplexes pages 5..8 between packet payload and weights under packet_phase. Repeating this change would double-count an existing optimization.",
        },
        "rank1_streamed_feature_sppf_ping_pong": {
            "expected_drm_direction": "roughly 20-30 equivalent DRM if only two feature banks remain",
            "mechanism": "Move phase-exclusive feature/SPPF intermediates to DDR-backed bounded ping-pong windows; retire only after Fence/ACK and preserve three-reader bandwidth.",
            "verification": ["lifetime proof with context overlap", "DDR bandwidth model", "module backpressure simulation", "full74 Golden", "quick SoC synthesis"],
            "risk": "very high: changes window-reader backpressure and DDR arbitration",
            "reject_if": ["any context overlap not covered", "latency/DDR traffic changes without model", "Golden or reset mismatch"],
        },
        "rank2_mirror_retirement_lifetime_reuse": {
            "expected_drm_direction": "up to roughly 18-24 equivalent DRM, subject to canonical payload and reader overlap",
            "mechanism": "Reuse mirror/retirement storage only across proven producer/consumer phase boundaries, keeping canonical quant/activated representation and output ordering.",
            "verification": ["consumer interval proof", "packet/Fence scoreboard", "module backpressure simulation", "full74 Golden", "quick SoC synthesis"],
            "risk": "high: output ordering and post head visibility can be corrupted",
            "reject_if": ["any live mirror overlap", "changed detection order", "DDR transaction or Golden mismatch"],
        },
    }

    report = {
        "kind": "C10_ARCHITECTURE_RESOURCE_AND_RUNTIME_AUDIT",
        "status": "ARCHITECTURE_SCREEN_ONLY",
        "mapping_evidence": str(mapping_path),
        "lifetime_evidence": str(lifetime_path),
        "source_sha256": {str(path): sha256(path) for path in (fabric_path, frontend_path, packet_path, tb_path, service_path)},
        "phase_contract": phase_contract,
        "runtime_contract": runtime_contract,
        "resource_budget": budgets,
        "largest_lifetime_buffers": large_buffers,
        "candidates": candidates,
        "decision": {
            "abankhybrid2": "REJECTED_FOR_PNR: measured 408.5/415 DRM, LUT +7800 and LUTRAM +5344; module saving was absorbed by post-pack remapping.",
            "next_candidate": "rank1_streamed_feature_sppf_ping_pong",
            "pnr_ready": False,
            "reason": "No structural candidate has yet produced measured whole-SoC DRM headroom; keep P&R stopped until quick synthesis shows material margin.",
        },
    }
    output = (args.report or design / "evidence/C10_ARCHITECTURE_DECISION_20261028.json").resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
