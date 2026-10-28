#!/usr/bin/env python3
"""Audit the SoC C10 graph74 firmware contract without running EDA or a board."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def require(text: str, pattern: str, label: str, checks: dict[str, bool]) -> None:
    checks[label] = re.search(pattern, text, re.MULTILINE) is not None


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()

    root = args.root.resolve()
    service = root / "software" / "npu_service.c"
    graph = root / "software" / "graph74.h"
    workspace = root.parent.parent
    upstream = workspace / "third_party" / "p125-npu" / "sim" / "latest_c10" / "firmware"
    upstream_main = upstream / "graph74_main.c"
    service_text = service.read_text(encoding="utf-8")
    graph_text = graph.read_text(encoding="utf-8")
    upstream_text = upstream_main.read_text(encoding="utf-8")

    checks: dict[str, bool] = {}
    require(service_text, r'#include\s+"graph74\.h"', "graph74_header_included", checks)
    require(service_text, r'for\s*\(unsigned index\s*=\s*2u;\s*index\s*<\s*74u;',
            "ops_2_through_73", checks)
    for offset, value in (("008", "1"), ("008", "2"), ("008", "4"), ("008", "8"),
                          ("600", "1")):
        require(service_text, rf'npu_write\(0x{offset},\s*{value}u?\)',
                f"write_0x{offset}_{value}", checks)
    for offset in ("610", "614", "618", "61c", "620", "624", "628", "62c",
                   "630", "634", "638", "63c", "640"):
        require(service_text, rf'npu_write\(0x{offset},', f"post_config_{offset}", checks)
    for offset in ("604", "674", "678", "67c", "680", "69c", "6a0"):
        require(service_text, rf'npu_read\(0x{offset}', f"golden_read_{offset}", checks)
    checks["golden_detection_window_0x684_to_0x698"] = bool(
        re.search(r"for\s*\(unsigned word\s*=\s*0u;\s*word\s*<\s*6u;.*?"
                  r"npu_read\(0x684u\s*\+\s*word\s*\*\s*4u\)",
                  service_text, re.DOTALL)
    )
    for token in ("C10_STATUS_OP0", "C10_STATUS_OP1", "C10_STATUS_GENERAL",
                  "C10_STATUS_SUBMIT_READY", "C10_STATUS_ERROR"):
        checks[f"status_contract_{token}"] = token in service_text

    descriptor_rows = len(re.findall(r"\{([^{}]+)\}", graph_text)) - 1  # enum braces
    checks["graph74_has_74_descriptors"] = descriptor_rows == 74
    checks["graph74_matches_upstream"] = sha256(graph) == sha256(upstream / "graph74.h")
    checks["post_and_result_contract_matches_upstream"] = all(
        value in upstream_text for value in (
            "wr(0x610,0x01f53b00u)", "wr(0x640,26214)", "wr(0x600,1)",
            "rd(0x604)!=8400u", "rd(0x6a0)!=1797171503u",
        )
    )

    required = [name for name, passed in checks.items() if not passed]
    report = {
        "kind": "C10_SOC_FIRMWARE_CONTRACT_AUDIT",
        "status": "STATIC_PASS_BUILD_PENDING" if not required else "STATIC_FAIL",
        "scope": "Local C10 graph74 firmware contract only; no P&R, bitstream or board claim.",
        "service": str(service),
        "service_sha256": sha256(service),
        "graph74": str(graph),
        "graph74_sha256": sha256(graph),
        "upstream_graph74_main": str(upstream_main),
        "upstream_graph74_main_sha256": sha256(upstream_main),
        "descriptor_rows": descriptor_rows,
        "checks": checks,
        "failed_checks": required,
        "build": "PENDING_TOOLCHAIN",
        "directed_simulation": "PENDING_FORMAL_SOC_FIRMWARE_BUILD",
        "board": "PENDING",
        "limitations": [
            "The service supplies graph operation IDs and endpoint post configuration; the C10 RTL owns descriptor semantics and DDR transactions.",
            "This audit does not prove firmware binary compatibility, CPU/NPU/DDR concurrency, P&R, timing, bitstream or hardware execution.",
        ],
    }
    report_path = args.report or (workspace / "evidence" / "C10_FIRMWARE_CONTRACT_IMPLEMENTED_20261028.json")
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))
    raise SystemExit(0 if not required else 1)


if __name__ == "__main__":
    main()
