"""Qualify exact Retire with the accepted Window C31/Reader18/Chain snapshot."""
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
PRIOR = ROOT / "results/20261027_114625_graph74_bottom_up_ddr_view_c31_exact_reader18_chain/RESULT.json"
MANIFEST = ROOT / "analysis/20261027_114557_DDR_VIEW_C31_FULL74_INPUT/INPUT_MANIFEST.json"
VARIANT = "bottom_up_retire_c02_exact_window31_reader18_chain"
NAME = "p125_graph74_retire.sv"


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def read(p):
    return json.loads(p.read_text(encoding="utf-8-sig"))


def save(p, obj):
    p.write_text(json.dumps(obj, indent=2) + "\n")


def prepare(screen):
    local = read(screen / "RESULT.json")
    assert local["status"] == "timing_pass_full74_pending" and local["functional"]["pass"] and local["rom_loaded"]
    assert local["parameters"] == {"MAX_NT": 8} and local["pds_rc"] == 0
    for name, identity in local["files_sha256"].items():
        assert sha(screen / name) == identity
    assert all(x["wns_ns"] >= 1 for x in local["metrics"]["setup"])
    assert all(x["wns_ns"] >= 0 for x in local["metrics"]["hold"])
    prior, batch = read(PRIOR), read(MANIFEST)
    assert prior["result"] == "pass_nominal_only" and prior["nominal_cycle_gate_pass"]
    assert prior["prepared_source_manifest_sha256"] == sha(MANIFEST)
    # The same ROM feeds standalone PDS, focused verification and nominal full74.
    rom_entry = next(v for p, v in prior["source_sha256"].items() if p.endswith("/data/silu.mem"))
    assert rom_entry == sha(screen / "silu.mem") == sha(ROOT / "data/silu.mem")
    out = ROOT / "analysis" / (datetime.now().strftime("%Y%m%d_%H%M%S") + "_RETIRE_C02_FULL74_INPUT")
    out.mkdir()
    rows, changed = [], []
    for row in batch["inputs"]:
        row = dict(row)
        original = windows_path(row["path"])
        assert sha(original) == row["sha256"]
        selected = original
        if row["role"] == "rtl" and original.name == NAME:
            selected = screen / "rtl" / NAME
            changed.append(NAME)
        dest = out / row["role"] / original.name
        dest.parent.mkdir(exist_ok=True)
        assert not dest.exists()
        shutil.copyfile(selected, dest)
        row.update(path=linux_path(dest), sha256=sha(dest), previous_sha256=row["sha256"])
        assert sha(dest) == sha(selected)
        rows.append(row)
    assert changed == [NAME]
    for src, name in [(Path(__file__), "run_retire_batch.py"), (screen / "RESULT.json", "retire_local_screen_RESULT.json"),
                      (screen / "CONFIGURATION.json", "retire_local_CONFIGURATION.json")]:
        dest = out / "provenance" / name
        assert not dest.exists()
        shutil.copyfile(src, dest)
        rows.append({"path": linux_path(dest), "sha256": sha(dest), "role": "provenance", "original": str(src)})
    batch.update(variant=VARIANT, inputs=rows, changed_from_prior=changed, baseline_result_sha256=sha(PRIOR),
                 baseline_manifest_sha256=sha(MANIFEST), local_screen=str(screen), local_screen_sha256=sha(screen / "RESULT.json"),
                 scope="Only production Retire replaced; accepted Window31/Reader18/Chain and all compute/golden/firmware retained byte-for-byte. Job/Fabric synthesis remains gated.")
    save(out / "INPUT_MANIFEST.json", batch)
    return out / "INPUT_MANIFEST.json"


def review(manifest, screen):
    batch = read(manifest)
    matches = [(p, read(p)) for p in (ROOT / "results").glob("*_graph74_" + VARIANT + "/RESULT.json")
               if read(p).get("prepared_source_manifest_sha256") == sha(manifest)]
    assert len(matches) == 1
    path, rec = matches[0]
    prior = read(PRIOR)
    assert rec["result"] == "pass_nominal_only" and rec["CPU74_nominal_function_pass"] and rec["nominal_cycle_gate_pass"]
    command = next(x["command"] for x in rec["runs"] if x["stage"] == "compile0")
    prev = {Path(r["path"]).name: r for r in read(MANIFEST)["inputs"] if r["role"] == "rtl"}
    changed = []
    for row in batch["inputs"]:
        assert sha(windows_path(row["path"])) == row["sha256"]
        if row["role"] == "rtl":
            assert row["path"] in command and rec["source_sha256"][row["path"]] == row["sha256"]
            if row["sha256"] != prev[Path(row["path"]).name]["sha256"]:
                changed.append(Path(row["path"]).name)
    assert changed == [NAME]
    assert rec["independent_oracles"] == prior["independent_oracles"]
    now, old = rec["measurements"][0], prior["measurements"][0]
    assert now["operator_checkpoints"] == old["operator_checkpoints"]
    fields = ["cycles", "ops", "conv", "raw32", "quant", "activated", "useful", "peak", "DDR_aw", "DDR_b", "DDR_ar", "detections", "verified_bytes"]
    assert all(now[k] == old[k] for k in fields)
    local = read(screen / "RESULT.json")
    result = {"status": "pass_local_timing_and_exact_nominal_full74", "module": "p125_graph74_retire", "candidate": "candidate02_sizes_registered_rom_bound",
              "source_sha256": sha(screen / "rtl" / NAME), "local_screen": str(screen / "RESULT.json"), "local_screen_sha256": sha(screen / "RESULT.json"),
              "parameters": local["parameters"], "metrics_post_synth": local["metrics"], "configuration_sha256": sha(screen / "CONFIGURATION.json"),
              "input_manifest": str(manifest), "input_manifest_sha256": sha(manifest), "full74": str(path), "full74_sha256": sha(path),
              "changed_rtl": changed, "all74_checkpoints_identical": True, "independent_oracles_identical": True,
              "measurements": {k: now[k] for k in fields}, "cycle_delta": now["cycles"] - old["cycles"],
              "promotion_scope": "Exact production Retire leaf only; preserve all remaining recursive parent gates.",
              "whole_NPU_timing_qualified": False, "whole_NPU_resources_qualified": False, "stress": "not_run", "route": "not_run", "goal_complete": False}
    save(manifest.parent / "REVIEW.json", result)
    print(json.dumps(result, indent=2), flush=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--screen", required=True, type=Path)
    ap.add_argument("--review-manifest", type=Path)
    args = ap.parse_args()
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
