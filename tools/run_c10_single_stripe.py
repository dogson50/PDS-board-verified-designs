"""Bounded cross-tool port checks and r17 Full74 for isolated storage candidates."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

REPO = Path(__file__).resolve().parents[1]
RTL = REPO / "third_party/p125-npu/rtl/p125_npu_c10_20261028"
BIN = Path("A:/modletech64_2020.4/win64")


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def linux(p):
    return "/mnt/" + p.drive[0].lower() + p.resolve().as_posix()[2:]


def run(cmd, out, name, budget):
    start = time.monotonic()
    with (out / (name + ".log")).open("w") as log:
        try:
            code = subprocess.run([str(x) for x in cmd], cwd=str(out), stdout=log,
                                  stderr=subprocess.STDOUT, timeout=budget).returncode
        except subprocess.TimeoutExpired:
            code = 124
    return {"command": [str(x) for x in cmd], "exit_code": code,
            "seconds": round(time.monotonic() - start, 3)}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--source", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--stage", choices=["modelsim", "verilator", "full74"], required=True)
    ap.add_argument("--reuse-obj", type=Path, help="Reuse a successful same-source Full74 compile only")
    ap.add_argument("--kind", choices=["a", "mirror", "paired-a"], default="a")
    ap.add_argument("--rtl-override", type=Path, action="append", default=[])
    ap.add_argument("--app-private-memh", type=Path, help="Explicit current firmware; default preserves frozen r17")
    args = ap.parse_args()
    if args.kind == "paired-a" and args.stage == "full74":
        raise RuntimeError("paired A is a port prototype, not an integrated C10 frontend")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    source = args.source.resolve()
    shutil.copy2(RTL / "silu.mem", out / "silu.mem")
    result = {"qualification": "ISOLATED_CANDIDATE_NO_PHYSICAL_OR_BOARD_PASS",
              "stage": args.stage, "source": str(source), "sha256": sha(source), "steps": []}
    version = subprocess.check_output(["wsl.exe", "-d", "Ubuntu-A", "--cd", linux(out), "--", "verilator", "--version"],
                                      stderr=subprocess.DEVNULL).decode(errors="replace").strip()
    result["verilator_version"] = version
    if args.stage != "full74":
        top = {"a": "tb_c10_single_stripe", "mirror": "tb_c10_single_mirror",
               "paired-a": "tb_c10_paired_a"}[args.kind]
        tb = REPO / ("tests/" + top + ".sv")
        sources = ([source, RTL / "p125_post_stream.sv", tb] if args.kind == "a" else
                   [source.parent / name for name in ("p125_mirror_storage_pool.sv",
                    "p125_feature_mirror_packets_external.sv", "p125_runtime_mirror_external.sv")] + [tb])
        if args.kind == "paired-a":
            sources = [source, tb]
        result["inputs"] = {str(p): sha(p) for p in sources}
        if args.stage == "modelsim":
            model_text = source.read_text()
            for declaration in (("wire[1:0][6:0]fill_m,exec_m;logic[1:0][6:0]mesh_m;",
                                "wire native_put=(|put)&&native144[write_owner];") if args.kind == "a" else []):
                if model_text.count(declaration) != 1:
                    raise RuntimeError("ModelSim declaration anchor changed")
                model_text = model_text.replace(declaration, "")
                anchor = "wire take_last_group=" if "fill_m" in declaration else "wire[8:0]native_shared_wa="
                model_text = model_text.replace(anchor, declaration + "\n " + anchor, 1)
            model_source = out / "model_source.sv"
            model_source.write_text(model_text)
            sources[0] = model_source
            result["modelsim_transform"] = ("Move two forward declarations only; same transformation on baseline/candidate"
                                             if args.kind == "a" else "IDENTITY")
            result["model_source_sha256"] = sha(model_source)
            ini = out / "modelsim.ini"
            ini.write_text("[Library]\nwork = " + (out / "work").as_posix() + "\n")
            steps = [([BIN / "vlib.exe", "work"], "vlib", 30),
                     ([BIN / "vlog.exe", "-sv", "-modelsimini", ini, "-work", "work"] + sources, "compile", 60),
                     ([BIN / "vsim.exe", "-batch", "-modelsimini", ini, "-onfinish", "stop", "work." + top,
                       "-do", "onerror {quit -code 1}; run -all; quit -code 0"], "run", 90)]
        else:
            prefix = ["wsl.exe", "-d", "Ubuntu-A", "--cd", linux(out), "--"]
            steps = [(prefix + ["verilator", "--binary", "--timing", "--assert", "-Wno-fatal", "-j", "8",
                               "--Mdir", "obj", "-o", "sim", "--top-module", top] +
                      [linux(p) for p in sources], "compile", 180),
                     (prefix + ["./obj/sim"], "run", 90)]
        marker = {"a": "C10_SINGLE_STRIPE_PORT_PASS", "mirror": "C10_SINGLE_MIRROR_PORT_PASS",
                  "paired-a": "C10_PAIRED_A_PORT_PASS"}[args.kind]
    else:
        old = REPO / "evidence/c10_freertos_sim_only_20261029_r13"
        app = args.app_private_memh or REPO / "evidence/c10_freertos_sim_only_20261029_r17_reuse_corrected/freertos_demo.app.private.memh"
        if not app.is_file():
            if args.app_private_memh: raise RuntimeError("explicit application preload missing")
            app = REPO / "evidence/c10_freertos_sim_only_20261029_r17/freertos_demo.app.private.memh"
        if not app.is_file():
            raise RuntimeError("r17 private preload missing")
        lines = (old / "sources.f").read_text().splitlines()
        overrides = {p.name: p.resolve() for p in [source] + args.rtl_override}
        for name, replacement in overrides.items():
            if sum(line.endswith("/" + name) for line in lines) != 1:
                raise RuntimeError("override filelist entry is not unique: " + name)
            lines = [linux(replacement) if line.endswith("/" + name) else line for line in lines]
        result["overrides_sha256"] = {name: sha(p) for name, p in overrides.items()}
        (out / "sources.f").write_text("\n".join(lines) + "\n")
        shutil.copy2(old / "boot.memh", out / "boot.memh")
        prefix = ["wsl.exe", "-d", "Ubuntu-A", "--cd", linux(out), "--"]
        golden = Path("A:/PDS-D750-c10-golden-inputs-20261028/sim")
        (out / "rtl/post").mkdir(parents=True)
        result["post_rom_sha256"] = {}
        for name in ("cy_exp.mem", "cy_sigmoid.mem"):
            rom = RTL / "post" / name
            target = out / "rtl/post" / name
            shutil.copy2(rom, target)
            result["post_rom_sha256"][name] = sha(target)
        includes = [golden / "deps/parent_selected/dataflow/P02_UPSTREAM/snapshot/source/cpu/core",
                    golden / "deps/parent_selected/dataflow/P02_UPSTREAM/snapshot/source/soc"]
        compile_cmd = prefix + ["verilator", "--timing", "--assert", "-DPRINTF_COND=0", "-Wno-fatal",
            "--threads", "1", "-Uverilator", "-GDDR_STRESS=0", "--top-module", "tb_graph74", "--binary",
            "-j", "8", "--output-split", "12000", "--output-split-cfuncs", "200", "-MAKEFLAGS", "OPT_GLOBAL=-O2",
            "--Mdir", "obj", "-o", "sim", "-f", "sources.f"] + ["+incdir+" + linux(p) for p in includes]
        cmd = prefix + ["timeout", "--signal=TERM", "--kill-after=5s", "900s", "stdbuf", "-oL", "-eL",
            "./obj/sim", "+BOOT=" + linux(out / "boot.memh"), "+APP_PRIVATE_MEMH=" + linux(app),
            "+DATA=" + linux(golden / "deps/ingress"), "+MODEL=" + linux(golden / "deps/workload/connected_model.hex"),
            "+RAW=" + linux(golden / "deps/workload/full_raw_int32.bin"),
            "+QUANT=" + linux(golden / "deps/workload/full_quant_reference.bin"),
            "+REFERENCE=" + linux(golden / "deps/workload/connected_reference.bin")]
        result["app_memh_sha256"] = sha(app)
        result["filelist_sha256"] = sha(out / "sources.f")
        result["resolved_rtl_inputs_sha256"] = {}
        for line in lines:
            if line.startswith('/mnt/'):
                path = Path(line[5].upper() + ':' + line[6:])
                result["resolved_rtl_inputs_sha256"][line] = sha(path)
        result["clock_qualification"] = "Inherited r13 CPU/UI170,NPU100 functional SIM_ONLY; not CPU125/NPU50 physical qualification"
        result["simulation_budget_seconds"] = 900
        # Linux timeout owns termination; the outer Windows wait includes its cleanup grace.
        steps = [(compile_cmd, "compile", 300), (cmd, "run", 915)]
        if args.reuse_obj:
            previous = json.loads((args.reuse_obj.parent / "RESULT.json").read_text())
            if previous["sha256"] != result["sha256"] or previous["filelist_sha256"] != result["filelist_sha256"]:
                raise RuntimeError("reuse source/filelist mismatch")
            if previous.get("resolved_rtl_inputs_sha256") != result["resolved_rtl_inputs_sha256"]:
                raise RuntimeError("reuse resolved RTL content mismatch or missing compile manifest")
            if previous["steps"][0]["exit_code"] != 0:
                raise RuntimeError("reuse compile was not successful")
            executable = args.reuse_obj.resolve() / "sim"
            result["reused_executable"] = {"path": str(executable), "sha256": sha(executable)}
            cmd[cmd.index('./obj/sim', len(prefix))] = linux(executable)
            steps = [(cmd, "run", 915)]
        marker = "PASS P125_CPU74"
    for cmd, name, budget in steps:
        entry = run(cmd, out, name, budget)
        result["steps"].append(entry)
        print(name, entry["exit_code"], entry["seconds"], flush=True)
        (out / "RESULT.json").write_text(json.dumps(result, indent=2) + "\n")
        if entry["exit_code"]:
            break
    log = (out / "run.log").read_text(errors="replace") if (out / "run.log").exists() else ""
    result["status"] = "PASS" if len(result["steps"]) == len(steps) and all(
        s["exit_code"] == 0 for s in result["steps"]) and marker in log and not re.search(
            r"\*\* (Fatal|Error)|%Error|Assertion failed|readmem file not found", log) else "FAIL_OR_TIMEOUT"
    result["markers"] = [s for s in log.splitlines() if "PASS" in s]
    (out / "RESULT.json").write_text(json.dumps(result, indent=2) + "\n")
    print(result["status"], "\n".join(result["markers"][-4:]), flush=True)
    return 0 if result["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
