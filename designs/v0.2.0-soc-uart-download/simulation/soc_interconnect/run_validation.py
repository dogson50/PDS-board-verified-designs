"""Compile and simulate the CPU D AXI soc_interconnect boundary."""
from datetime import datetime, timezone
from pathlib import Path
import json
import os
import re
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
MODELSIM = Path(r"D:\modeltech64_2020.4")
PDS = Path(r"D:\pango\PDS_2025.2-ads\bin\pds_shell.exe")


def run(command, cwd, log, timeout=180):
    with log.open("wb") as stream:
        result = subprocess.run(command, cwd=cwd, stdout=stream, stderr=subprocess.STDOUT,
                                creationflags=subprocess.CREATE_NO_WINDOW, timeout=timeout,
                                env=dict(os.environ, MODEL_TECH=str(MODELSIM / "win64"),
                                         MTI_HOME=str(MODELSIM), VSCODE_CWD=""))
    return result.returncode, log.read_text(encoding="utf-8", errors="replace")


def simulate():
    work = HERE / "modelsim"
    work.mkdir(exist_ok=True)
    commands = [
        [str(MODELSIM / "win64/vlib.exe"), "work"],
        [str(MODELSIM / "win64/vlog.exe"), "-sv", "-work", str(work / "work"),
         "+incdir+" + str(ROOT / "source/soc"),
         str(ROOT / "source/soc/soc_axi_addr_decoder.v"),
         str(ROOT / "source/soc/soc_axi_master_mux.v"),
         str(ROOT / "source/soc/soc_interconnect.v"), str(HERE / "tb_soc_interconnect.sv")],
        [str(MODELSIM / "win64/vsim.exe"), "-batch", "-modelsimini", str(MODELSIM / "modelsim.ini"),
         "work.tb_soc_interconnect", "-do", "run -all; quit -f"],
    ]
    stages = []
    transcript = ""
    for name, command in zip(["vlib", "vlog", "vsim"], commands):
        code, transcript = run(command, work, work / (name + ".log"))
        stages.append({"stage": name, "exit_code": code,
                       "log": (work / (name + ".log")).relative_to(ROOT).as_posix(),
                       "command": command})
        if code:
            break
    report = {"time_utc": datetime.now(timezone.utc).isoformat(),
              "success": len(stages) == 3 and all(x["exit_code"] == 0 for x in stages)
                         and "SOC_INTERCONNECT_PASS" in transcript
                         and "SOC_INTERCONNECT_FAIL" not in transcript,
              "scope": "CPU D AXI one-to-two storage/MMIO router; I AXI is direct to Imemory_subsystem",
              "stages": stages,
              "markers": re.findall(r"^# SOC_INTERCONNECT_.*", transcript, re.M)}
    (HERE / "SIMULATION_RESULTS.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report), flush=True)
    return report["success"]


def compile_pds():
    work = HERE / "pds_soc_interconnect"
    work.mkdir(exist_ok=True)
    lines = ["set_arch -family Logos2 -device PG2L200H -package FBB676 -speedgrade -6",
             "add_design {" + (ROOT / "source/soc/soc_axi_addr_decoder.v").as_posix() + "}",
             "add_design {" + (ROOT / "source/soc/soc_axi_master_mux.v").as_posix() + "}",
             "add_design {" + (ROOT / "source/soc/soc_interconnect.v").as_posix() + "}",
             "compile -top_module soc_interconnect -verilog_standard Verilog_2001 -include_path {" + (ROOT / "source/soc").as_posix() + "}",
             "puts {SOC_INTERCONNECT_COMPILE_FINISHED soc_interconnect}"]
    script = work / "compile.tcl"
    script.write_text("\n".join(lines) + "\n", encoding="utf-8")
    log = work / "compile_console.log"
    code, content = run([str(PDS), "-file", str(script), "-work_dir", str(work),
                         "-project_name", "check_soc_interconnect"], work, log)
    result = {"top": "soc_interconnect", "success": code == 0 and not re.findall(r"^E:.*$", content, re.M)
              and "Action Compile: Export DB successfully." in content
              and "SOC_INTERCONNECT_COMPILE_FINISHED soc_interconnect" in content,
              "exit_code": code, "errors": re.findall(r"^E:.*$", content, re.M),
              "log": log.relative_to(ROOT).as_posix(),
              "warning_count": len(re.findall(r"^W:", content, re.M))}
    report = {"time_utc": datetime.now(timezone.utc).isoformat(), "success": result["success"],
              "scope": "PDS standalone compile of decoder, one-to-two router, and D-only facade",
              "device": "PG2L200H-6FBB676", "results": [result]}
    (HERE / "COMPILE_RESULTS.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report), flush=True)
    return report["success"]


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["sim", "pds"])
    args = parser.parse_args()
    raise SystemExit(0 if (simulate() if args.mode == "sim" else compile_pds()) else 1)
