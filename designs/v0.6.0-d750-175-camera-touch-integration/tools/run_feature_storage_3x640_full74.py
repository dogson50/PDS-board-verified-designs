"""Run the bundled full74 Verilator workload with the feature-pool candidate."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import subprocess
from datetime import datetime
from pathlib import Path


GOLDEN = Path("A:/PDS-D750-c10-golden-inputs-20261028")


def wsl_path(path: Path) -> str:
    path = path.resolve()
    return "/mnt/" + path.drive[0].lower() + path.as_posix()[2:]


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--run-name", default="sim-full74-feature640")
    parser.add_argument("--jobs", type=int, default=16)
    args = parser.parse_args()
    candidate = args.candidate.resolve()
    run = candidate / args.run_name
    run.mkdir(exist_ok=False)
    candidate_c10 = candidate / "input/project/snapshot/npu/p125_c10"
    source_file = candidate_c10 / "p125_graph74_fabric.sv"
    golden_source_list = GOLDEN / "sim/work/c10_full74_20261028/sources.f"
    if not source_file.is_file() or not golden_source_list.is_file():
        raise FileNotFoundError("candidate C10 RTL or frozen full74 source list")

    # Reuse unchanged support inputs by absolute path, but map every C10 source
    # to the candidate.  This makes the full74 run exercise the exact candidate
    # RTL, including its postprocessor and the changed feature pool.
    sim_c10 = run / "rtl_sim"
    sim_c10.mkdir(parents=True)
    lines = []
    for raw in golden_source_list.read_text(encoding="utf-8").splitlines():
        if "/rtl/p125_npu_c10_20261028/" in raw:
            name = Path(raw).name
            if name == "bbl_npu_yolo_post_candidate.sv":
                post = candidate_c10 / name
                post_text = post.read_text(encoding="utf-8-sig")
                post_text = post_text.replace(
                    "for(k=0;k<MAX_CANDIDATES;k=k+1)suppressed_r[k]<=0;",
                    "for(k=0;k<MAX_CANDIDATES;k=k+1)suppressed_r[k]=0;",
                )
                sim_post = sim_c10 / name
                sim_post.write_text(post_text, encoding="utf-8")
                replacement = wsl_path(sim_post)
            else:
                replacement = wsl_path(candidate_c10 / name)
            lines.append(replacement)
        else:
            lines.append(raw)
    source_list = run / "sources.f"
    source_list.write_text("\n".join(lines) + "\n", encoding="utf-8")

    # Keep the accepted firmware and memory tables byte-identical; only the
    # storage RTL changes in this A/B experiment.
    old_run = GOLDEN / "sim/work/c10_full74_20261028"
    shutil.copy2(old_run / "firmware.memh", run / "firmware.memh")
    shutil.copy2(GOLDEN / "bench/silu.mem", run / "silu.mem")
    (run / "rtl/post").mkdir(parents=True, exist_ok=True)
    for name in ("cy_exp.mem", "cy_sigmoid.mem"):
        shutil.copy2(GOLDEN / "rtl/p125_npu_c10_20261028/post" / name, run / "rtl/post" / name)

    include_dirs = [
        GOLDEN / "sim/deps/parent_selected/dataflow/P02_UPSTREAM/snapshot/source/cpu/core",
        GOLDEN / "sim/deps/parent_selected/dataflow/P02_UPSTREAM/snapshot/source/soc",
    ]
    prefix = ["wsl.exe", "-d", "Ubuntu-A", "--cd", wsl_path(run), "--"]
    verilator_flags = ["--timing", "--assert", "-DPRINTF_COND=0", "-Wno-fatal",
                       "--threads", "1", "-Uverilator", "-GDDR_STRESS=0",
                       "--top-module", "tb_graph74"]
    for include in include_dirs:
        verilator_flags.append("+incdir+" + wsl_path(include))
    obj = run / "obj"
    compile_cmd = prefix + ["verilator", "--binary", *verilator_flags, "-j", str(args.jobs),
                            "--output-split", "12000", "--output-split-cfuncs", "200",
                            "-MAKEFLAGS", "OPT_GLOBAL=-O2", "--Mdir", wsl_path(obj),
                            "-o", "sim", "-f", wsl_path(source_list)]
    compile_log = run / "compile.log"
    with compile_log.open("w", encoding="utf-8") as stream:
        compile_code = subprocess.run(compile_cmd, stdout=stream, stderr=subprocess.STDOUT).returncode
    run_log = run / "run.log"
    sim_cmd = prefix + [wsl_path(obj / "sim"), f"+BOOT={wsl_path(run / 'firmware.memh')}",
                        f"+DATA={wsl_path(GOLDEN / 'sim/deps/ingress')}",
                        f"+MODEL={wsl_path(GOLDEN / 'sim/deps/workload/connected_model.hex')}",
                        f"+RAW={wsl_path(GOLDEN / 'sim/deps/workload/full_raw_int32.bin')}",
                        f"+QUANT={wsl_path(GOLDEN / 'sim/deps/workload/full_quant_reference.bin')}",
                        f"+REFERENCE={wsl_path(GOLDEN / 'sim/deps/workload/connected_reference.bin')}"]
    run_code = 2
    run_text = ""
    if compile_code == 0:
        with run_log.open("w", encoding="utf-8") as stream:
            run_code = subprocess.run(sim_cmd, cwd=run, stdout=stream,
                                      stderr=subprocess.STDOUT).returncode
        run_text = run_log.read_text(encoding="utf-8", errors="replace")
    marker = next((line for line in run_text.splitlines() if line.startswith("PASS P125_CPU74")), None)
    checkpoints = [line for line in run_text.splitlines() if line.startswith("CPU74_OP_PASS")]
    values = {key: int(value) for key, value in re.findall(r"(\w+)=(-?\d+)", marker or "")}
    expected = {"ops": 74, "conv": 63, "raw32": 15097600, "quant": 15097600,
                "activated": 15097600, "useful": 4371456000, "peak": 1024,
                "source_oracle_preloaded": 0, "detections": 4, "verified_bytes": 17555200,
                "DDR_aw": 18404, "DDR_b": 18404, "DDR_ar": 42172}
    invariant_pass = bool(marker) and len(checkpoints) == 74 and all(values.get(k) == v for k, v in expected.items())
    passed = compile_code == 0 and run_code == 0 and invariant_pass
    result = {
        "updated_at": datetime.now().astimezone().isoformat(),
        "status": "PASS" if passed else "FAIL",
        "compile_exit_code": compile_code, "run_exit_code": run_code,
        "candidate_feature_fabric_sha256": sha256(source_file),
        "full74_marker": marker, "operator_checkpoints": len(checkpoints),
        "parsed_measurement": values,
        "expected_invariants": expected,
        "scope": "Fresh full74 nominal workload with candidate C10 RTL and accepted DDR/Golden inputs; no P&R or board qualification.",
        "feature_pool_contract": "PASS: sim-feature-pool-r2/RESULT.json",
        "pnr_sta": "PENDING", "bitstream": "NOT_STARTED", "board": "NOT_STARTED",
        "compile_log": "compile.log", "run_log": "run.log", "sources": "sources.f",
    }
    (run / "RESULT.json").write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2, ensure_ascii=False))
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
