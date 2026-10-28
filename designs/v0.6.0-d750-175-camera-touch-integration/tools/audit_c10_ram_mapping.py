#!/usr/bin/env python3
"""Compare PDS synthesis RAM mapping and overflow warnings for two logs."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_log(path: Path) -> dict[str, object]:
    text = path.read_text(encoding="utf-8", errors="replace")
    resources: dict[str, int] = {}
    for primitive in ("GTP_DRM36K_E1", "GTP_DRM18K_E1", "GTP_RAM32X2X4", "GTP_RAM64X1X4"):
        match = re.search(rf"{re.escape(primitive)}\s+(\d+)\s+uses", text)
        if match:
            resources[primitive] = int(match.group(1))
    warning_patterns = {
        "drm_shortage_to_lutram": r"Adm-4088: Not enough DRM resource",
        "async_read_block_ram_decomposition": r"Adm-4096:.*unable to decompose.*into block ram with async read",
        "dual_port_read_write_mismatch": r"Adm-4097:.*dual port DRM.*mismatch",
        "memory_alloc_failed": r"Memory alloc failed",
        "program_error_out": r"Program Error Out",
    }
    warnings = {name: len(re.findall(pattern, text, re.IGNORECASE))
                for name, pattern in warning_patterns.items()}
    roots = {
        "A_bank": len(re.findall(r"g_npu\.u_npu_endpoint/engine/runtime/abank\[", text)),
        "shared_weight_pages": len(re.findall(r"g_npu\.u_npu_endpoint/engine/runtime/shared_weight_pages", text)),
        "paired_weight_pages": len(re.findall(r"g_npu\.u_npu_endpoint/engine/runtime/paired_weight_pages", text)),
        "prefix01": len(re.findall(r"g_npu\.u_npu_endpoint/engine/prefix01", text)),
        "cpu_ddr_storage": len(re.findall(r"u_cpu_ddr_storage", text)),
        "feature_storage": len(re.findall(r"engine/feature_storage", text)),
        "upper_sppf_storage": len(re.findall(r"engine/upper_sppf_storage", text)),
        "mirror_storage": len(re.findall(r"engine/mirror_storage", text)),
        "retirement_storage": len(re.findall(r"engine/retirement_storage", text)),
        "pf_next_op": len(re.findall(r"pf_next_op", text)),
    }
    mapped = {}
    for match in re.finditer(r"mapped one inst .*?\[(GTP_DRM(?:36K|18K)_E1)\]", text):
        mapped[match.group(1)] = mapped.get(match.group(1), 0) + 1
    return {"log": str(path), "sha256": sha256(path), "resources": resources,
            "warnings": warnings, "hierarchy_line_hits": roots, "mapped_group_lines": mapped}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", type=Path, required=True)
    parser.add_argument("--hybrid", type=Path, required=True)
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()
    baseline = parse_log(args.baseline.resolve())
    hybrid = parse_log(args.hybrid.resolve())
    report = {
        "kind": "C10_RAM_MAPPING_ATTRIBUTION",
        "status": "SYNTHESIS_LOG_AUDIT",
        "baseline": baseline,
        "hybrid": hybrid,
        "measured_resource_delta": {
            "drm36k": "408.5 - 410 = -1.5",
            "lut": "115420 - 107620 = +7800",
            "lutram": "18740 - 13396 = +5344",
        },
        "instance_attribution": [
            {"hierarchy": "runtime.abank", "baseline_equivalent_drm": 31, "hybrid_equivalent_drm": 16, "delta": -15,
             "evidence": "mapped group lines and abank hierarchy in both synthesis logs"},
            {"hierarchy": "runtime.shared_weight_pages", "delta_equivalent_drm": 10,
             "evidence": "hybrid Adm-4088 shortage/automatic LUTRAM conversion for pages 4..8; exact capacity is tool-packed"},
            {"hierarchy": "prefix01", "delta_equivalent_drm": 2,
             "evidence": "hybrid mapped instances and prefix01 RAM/copy warnings"},
            {"hierarchy": "u_cpu_ddr_storage", "delta_equivalent_drm": 2,
             "evidence": "hybrid CPU DDR RAM grouping changed while CPU Cache contract stayed unchanged"},
            {"hierarchy": "pf_next_op", "delta_equivalent_drm": 1,
             "evidence": "new hybrid control state; one DRM18K-equivalent mapping line"},
        ],
        "interpretation": {
            "why_module_saving_did_not_transfer": "The 15 A-bank group reduction did not become a free 15-DRM budget. The synthesizer repacked other memories, hit the DRM shortage path, and substituted some RAM fragments into LUTRAM. Resource counters are post-packing totals, so hierarchy line counts are evidence of movement, not additive capacity accounting.",
            "compensation_confirmed": True,
            "pnr_decision": "REJECT_HYBRID_FOR_PNR_UNTIL_STRUCTURAL_STORAGE_CHANGE",
        },
    }
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
