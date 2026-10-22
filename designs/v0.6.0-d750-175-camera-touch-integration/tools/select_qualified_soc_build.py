"""Bind existing routed qualification, fresh RTL evidence and SRAM bitstream."""
import argparse
import json
from datetime import datetime
from pathlib import Path

from audit_frozen_input_equivalence import checked_manifest, sha


def load(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def require(condition, message):
    if not condition:
        raise ValueError(message)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("loader", type=Path)
    args = parser.parse_args()
    candidate, loader = args.candidate.resolve(), args.loader.resolve()
    manifest = checked_manifest(candidate)
    manifest_hash = sha(candidate / "INPUT_MANIFEST.json")
    coverage = load(candidate / "TIMING_COVERAGE_REVIEW.json")
    require(coverage["status"] == "PASS" and coverage["manifest_sha256"] == manifest_hash,
            "Coverage does not qualify these frozen inputs")
    routed = candidate / "prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_pnr.adf"
    require(sha(routed) == coverage["pnr_adf_sha256"], "Routed checkpoint changed")
    evidence = {}
    for name in ("STA_SUMMARY.json", "cdc-pin-audit-r1/STA_PIN_AUDIT.json"):
        report = load(candidate / name)
        require(report["reported_checks_status"] == "PASS", "Timing failed: " + name)
        require(sha(Path(report["report"])) == report["sha256"], "STA report changed: " + name)
        evidence[name] = sha(candidate / name)
    init = candidate / "BOOT_NPU_ROM_INIT_AUDIT.json"
    require(load(init)["passed"], "Mapped initialization failed")
    evidence[init.name] = sha(init)
    for folder in ("sim-subsystems-r1", "sim-cpu-uncached-uart-r1", "sim-gui-preload-r2"):
        path = candidate / folder / "RESULT.json"
        sim = load(path)
        require(sim["passed"] and sim["input_manifest_sha256"] == manifest_hash,
                "RTL evidence does not match: " + folder)
        evidence[folder + "/RESULT.json"] = sha(path)
    loader_hash = sha(loader)
    require(load(loader.with_name("LOADER_IMAGE.json"))["loader_image_sha256"] == loader_hash,
            "Loader metadata mismatch")
    sim = load(candidate / "sim-cpu-uncached-uart-r1/RESULT.json")
    require(sim["uart_loader_bin_sha256"] == loader_hash, "Loader was not simulated")
    log = (candidate / "bitstream_stdout.log").read_text(encoding="utf-16")
    require("SOC125_QUALIFIED_BITSTREAM_DONE" in log, "Bitstream generation incomplete")
    bit = candidate / "prj_tasks/pnr_1/generate_bitstream/d750_b044_lcd_touch_integration.sbit"
    require(bit.stat().st_size > 1000000, "Empty or implausibly small bitstream")
    result = {
        "created_at": datetime.now().astimezone().isoformat(),
        "candidate": str(candidate), "bitstream": str(bit), "sha256": sha(bit),
        "cpu_hz": manifest["cpu_hz"], "npu_hz": manifest["npu_hz"],
        "enable_npu": manifest["enable_npu"],
        "scratchpad_banks": manifest["scratchpad_banks"],
        "scratchpad_depth": manifest["scratchpad_depth"],
        "timing_status": "PASS", "timing_coverage_status": "PASS", "rtl_sim_status": "PASS",
        "rtl_sim_scope": "Subsystems and CPU real UART/DDR RAM model/NPU Golden; not physical DDR or board",
        "manifest_sha256": manifest_hash, "pnr_adf_sha256": sha(routed),
        "loader_sha256": loader_hash, "qualification_evidence": evidence,
        "coverage_review_sha256": sha(candidate / "TIMING_COVERAGE_REVIEW.json"),
        "board_status": "PENDING", "user_field_acceptance": "PENDING",
        "github_push_allowed": False,
    }
    output = candidate / "selected_build.json"
    require(not output.exists(), "Refusing to overwrite selected_build")
    output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
