"""Freeze one audited chain-tier full74 input set, then dispatch under leases."""
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

from p125_environment import PROFILE, contract, linux_path
from p125_execution_lease import serial_lease

ROOT = Path(__file__).resolve().parents[1]
PRIOR = ROOT / "results/20261027_082542_graph74_camera_quant_prefix_arch67_exact/RESULT.json"
RTL = Path(r"E:/PDS_CPU/p125-npu-yolov8-d750/rtl/arch67_weight_cursor_timing")
READER = ROOT / "full74/variants/20261026_230000_MODULE_p125_unified_tagged_read_engine_candidate18_emit_live_credit_threads4/rtl/p125_unified_tagged_read_engine.sv"
CHAIN_FILES = ["p125_stream_fifo.sv", "p125_sppf_stream.sv", "p125_pool5_stream.sv", "p125_retire_channels.sv", "p125_feature_mirror_packets_external.sv", "p125_activation_mirror_packets.sv"]


def long_path(path):
    return Path("\\\\?\\" + str(path.resolve()))


def sha(path):
    return hashlib.sha256(long_path(path).read_bytes()).hexdigest()


def windows_path(value):
    if value.startswith("/mnt/"):
        return Path(value[5].upper() + ":/" + value[7:])
    return Path(value)


def prepare():
    prior = json.loads(PRIOR.read_text())
    assert prior["result"] == "pass_nominal_only" and prior["CPU74_nominal_function_pass"]
    assert prior["measurements"][0]["cycles"] == 5329783
    cmd = next(x["command"] for x in prior["runs"] if x["stage"] == "compile0")
    compiled = [p for p in cmd if Path(p).suffix in (".sv", ".v")]
    assert len(compiled) == len(set(Path(p).name for p in compiled))
    rows = []
    for value, identity in prior["source_sha256"].items():
        original = windows_path(value)
        if value in compiled:
            role = "rtl"
        elif original.suffix == ".vh":
            role = "include"
        elif original.name in ("graph74_main.c", "graph74.h", "cpu_start.S", "cpu_link.ld"):
            role = "firmware"
        else:
            continue
        selected = PRIOR.parent / "source" / original.relative_to(ROOT)
        assert sha(selected) == identity, selected
        if original.name == READER.name:
            selected = READER
            assert sha(selected) == "4aa65c57a42297a08fbe0de9d129748afe6a3cb699ce74c9e56092bb9eae2de4"
        rows.append({"original": str(original), "source": selected, "sha256": sha(selected), "role": role})
    assert sum(r["role"] == "rtl" for r in rows) == len(compiled)
    selected = {r["source"].name: r for r in rows}
    assert all(selected[n]["sha256"] == sha(RTL / n) for n in CHAIN_FILES)
    assert selected["p125_mirror_writeback.sv"]["sha256"] == "fa3084dc5368ffffae7c0dc71a57d97c0f0bc26443406206ce4542e72f749c36"
    out = ROOT / "analysis" / (datetime.now().strftime("%Y%m%d_%H%M%S") + "_BOTTOM_UP_CHAIN_FULL74_INPUT")
    out.mkdir()
    provenance = [PRIOR, PROFILE, ROOT / "tools/run_graph74.py", ROOT / "tools/run_bottom_up_chain_batch.py", ROOT / "tools/run_graph74_nominal_bottom_up.py", ROOT / "tools/p125_environment.py"]
    for p in provenance:
        rows.append({"original": str(p), "source": p, "sha256": sha(p), "role": "provenance"})
    for row in rows:
        source = row.pop("source")
        dest = out / row["role"] / source.name
        dest.parent.mkdir(exist_ok=True)
        assert not dest.exists(), dest
        shutil.copyfile(long_path(source), long_path(dest))
        assert sha(dest) == row["sha256"]
        row["path"] = linux_path(dest)
    batch = {"schema": "p125.immutable_full74_batch.v1", "variant": "bottom_up_chain_exact_reader18", "simulation_profiles": ["nominal"], "inputs": rows,
        "chain_sources": {n: selected[n]["sha256"] for n in CHAIN_FILES}, "changed_from_prior": [READER.name], "baseline_result_sha256": sha(PRIOR), "scope": "Exact recursive chain children and Reader18 support; independent Job/Window and compute candidates are not promoted by this gate", "goal_complete": False}
    path = out / "INPUT_MANIFEST.json"
    path.write_text(json.dumps(batch, indent=2) + "\n")
    return path


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--prepare-only", action="store_true")
    ap.add_argument("--input-manifest", type=Path)
    args = ap.parse_args()
    if args.prepare_only:
        assert args.input_manifest is None
        print(prepare())
        return
    with serial_lease(simulation=True):
        subprocess.run([sys.executable, str(ROOT / "tools/check_p125_environment.py")], check=True, capture_output=True)
        manifest = args.input_manifest.resolve() if args.input_manifest else prepare()
        manifest.relative_to(ROOT / "analysis")
        print(manifest, flush=True)
        runner = ROOT / "tools/run_graph74_nominal_bottom_up.py"
        command = ["wsl.exe", "-d", contract()["wsl_distribution"], "--", "python3", linux_path(runner), "--input-manifest", linux_path(manifest)]
        with (manifest.parent / "launcher.log").open("w", encoding="utf-8") as log:
            p = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT)
        print("full74_returncode", p.returncode, flush=True)
        raise SystemExit(p.returncode)


if __name__ == "__main__":
    main()
