"""Bind one locally qualified Window into the exact passing Reader18/Chain set."""
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

from p125_environment import linux_path
from run_bottom_up_chain_batch import windows_path

ROOT = Path(__file__).resolve().parents[1]
PRIOR = ROOT / "results/20261027_104229_graph74_bottom_up_chain_exact_reader18/RESULT.json"
MANIFEST = ROOT / "analysis/20261027_104127_BOTTOM_UP_CHAIN_FULL74_INPUT/INPUT_MANIFEST.json"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def save(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n")


def prepare(screen):
    result = read(screen / "RESULT.json")
    assert result["status"] == "timing_pass_full74_pending" and result["functional"]["pass"]
    assert result["parameters"] == {"MAX_ROW_WORDS": 640, "RING": 12, "EXTERNAL_ADDRESS_PREP": 1}
    for name, identity in result["files_sha256"].items():
        assert sha(screen / name) == identity
    assert result["pds_rc"] == 0 and all(x["wns_ns"] >= 1 for x in result["metrics"]["setup"])
    assert all(x["wns_ns"] >= 0 for x in result["metrics"]["hold"])
    prior, batch = read(PRIOR), read(MANIFEST)
    assert prior["result"] == "pass_nominal_only" and prior["nominal_cycle_gate_pass"]
    assert prior["prepared_source_manifest_sha256"] == sha(MANIFEST)
    out = ROOT / "analysis" / (datetime.now().strftime("%Y%m%d_%H%M%S") + "_DDR_VIEW_C31_FULL74_INPUT")
    out.mkdir()
    changed = []
    rows = []
    for row in batch["inputs"]:
        row = dict(row)
        original = windows_path(row["path"])
        assert sha(original) == row["sha256"]
        source = original
        if original.name == "p125_graph74_ddr_view4.sv" and row["role"] == "rtl":
            source = screen / "candidate.sv"
            changed.append(original.name)
        dest = out / row["role"] / original.name
        dest.parent.mkdir(exist_ok=True)
        assert not dest.exists()
        shutil.copyfile(source, dest)
        row.update(path=linux_path(dest), sha256=sha(dest), previous_sha256=row["sha256"])
        assert sha(dest) == sha(source)
        rows.append(row)
    assert changed == ["p125_graph74_ddr_view4.sv"]
    for source in [Path(__file__), screen / "RESULT.json", ROOT / "tools/audit_ddr_view_collision_factor.py", ROOT / "analysis/P125_DDR_VIEW_COLLISION_FACTOR_PROOF_20261027.json"]:
        name = "ddr_view_local_screen_RESULT.json" if source == screen / "RESULT.json" else source.name
        dest = out / "provenance" / name
        assert not dest.exists()
        shutil.copyfile(source, dest)
        rows.append({"path": linux_path(dest), "sha256": sha(dest), "role": "provenance", "original": str(source)})
    batch.update(variant="bottom_up_ddr_view_c31_exact_reader18_chain", inputs=rows,
                 changed_from_prior=changed, baseline_result_sha256=sha(PRIOR),
                 baseline_manifest_sha256=sha(MANIFEST), local_screen=str(screen), local_screen_sha256=sha(screen / "RESULT.json"),
                 scope="One Window leaf candidate with unchanged exact Reader18/Chain and remaining production sources; Job/Fabric synthesis remains locked.",
                 capacity_scope="Compute RTL and parameters unchanged byte-for-byte from prior normal full74. No new mapped whole-NPU capacity or resource qualification claimed.")
    save(out / "INPUT_MANIFEST.json", batch)
    return out / "INPUT_MANIFEST.json"


def review(manifest, screen):
    batch = read(manifest)
    matches = []
    for path in (ROOT / "results").glob("*_graph74_bottom_up_ddr_view_c31_exact_reader18_chain/RESULT.json"):
        rec = read(path)
        if rec.get("prepared_source_manifest_sha256") == sha(manifest):
            matches.append((path, rec))
    assert len(matches) == 1
    path, rec = matches[0]
    prior = read(PRIOR)
    assert rec["result"] == "pass_nominal_only" and rec["CPU74_nominal_function_pass"] and rec["nominal_cycle_gate_pass"]
    command = next(x["command"] for x in rec["runs"] if x["stage"] == "compile0")
    changed = []
    prior_files = {Path(row["path"]).name: row for row in read(MANIFEST)["inputs"] if row["role"] == "rtl"}
    for row in batch["inputs"]:
        assert sha(windows_path(row["path"])) == row["sha256"]
        if row["role"] == "rtl":
            assert row["path"] in command and rec["source_sha256"][row["path"]] == row["sha256"]
            name = Path(row["path"]).name
            if row["sha256"] != prior_files[name]["sha256"]:
                changed.append(name)
    assert changed == ["p125_graph74_ddr_view4.sv"]
    assert rec["independent_oracles"] == prior["independent_oracles"]
    measured, baseline = rec["measurements"][0], prior["measurements"][0]
    assert measured["operator_checkpoints"] == baseline["operator_checkpoints"]
    fields = ["cycles", "ops", "conv", "raw32", "quant", "activated", "useful", "peak", "DDR_aw", "DDR_b", "DDR_ar", "detections", "verified_bytes"]
    assert all(measured[k] == baseline[k] for k in fields)
    result = {"status": "pass_local_timing_and_exact_nominal_full74", "module": "p125_graph74_ddr_view4", "candidate": "candidate31_piece_y_factor",
              "source_sha256": sha(screen / "candidate.sv"), "local_screen": str(screen / "RESULT.json"), "local_screen_sha256": sha(screen / "RESULT.json"),
              "parameters": read(screen / "RESULT.json")["parameters"], "metrics_post_synth": read(screen / "RESULT.json")["metrics"],
              "input_manifest": str(manifest), "input_manifest_sha256": sha(manifest), "full74": str(path), "full74_sha256": sha(path),
              "changed_rtl": changed, "all74_checkpoints_identical": True, "independent_oracles_identical": True,
              "measurements": {k: measured[k] for k in fields}, "cycle_delta": measured["cycles"] - baseline["cycles"],
              "promotion_scope": "Exact production Window leaf only; parent Job/Fabric requires all other recursive gates.",
              "whole_NPU_timing_qualified": False, "whole_NPU_resources_qualified": False, "stress": "not_run", "route": "not_run", "goal_complete": False}
    save(manifest.parent / "REVIEW.json", result)
    print(json.dumps(result, indent=2), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--screen", required=True, type=Path)
    parser.add_argument("--review-manifest", type=Path)
    args = parser.parse_args()
    screen = args.screen.resolve()
    if args.review_manifest:
        review(args.review_manifest.resolve(), screen)
    else:
        manifest = prepare(screen)
        print(manifest, flush=True)
        rc = subprocess.run([sys.executable, ROOT / "tools/run_bottom_up_chain_batch.py", "--input-manifest", manifest]).returncode
        if rc:
            raise SystemExit(rc)
        review(manifest, screen)
