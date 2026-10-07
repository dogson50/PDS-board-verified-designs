"""Compile and simulate the UART download/session boundary."""
from datetime import datetime, timezone
from pathlib import Path
import json, os, re, subprocess

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
MODEL = Path(r"D:\modeltech64_2020.4\win64")
WORK = HERE / "modelsim"
WORK.mkdir(parents=True, exist_ok=True)
env = dict(os.environ, MODEL_TECH=str(MODEL), MTI_HOME=str(MODEL.parent), VSCODE_CWD="")
rtl = [ROOT / "source/uart/uart_rx_phy.v", ROOT / "source/uart/uart_tx_phy.v",
       ROOT / "source/uart/uart_tx_arbiter.v", ROOT / "source/uart/uart_remote_entry.v",
       ROOT / "source/uart/uart_loader.v", ROOT / "validation/uart_download/tb_uart_download.sv"]
stages = []

def run(name, command):
    log = WORK / (name + ".log")
    with log.open("w", encoding="utf-8") as stream:
        p = subprocess.run(command, cwd=WORK, env=env, stdout=stream,
                           stderr=subprocess.STDOUT, timeout=300)
    stages.append({"stage": name, "exit_code": p.returncode,
                   "log": str(log.relative_to(ROOT)), "command": command})
    return p.returncode

if run("vlib", [str(MODEL / "vlib.exe"), "work"]): raise SystemExit(1)
if run("vlog", [str(MODEL / "vlog.exe"), "-sv", "-work", str(WORK / "work")] +
       [str(x) for x in rtl]): raise SystemExit(1)
if run("vsim", [str(MODEL / "vsim.exe"), "-batch", "-modelsimini",
                 str(MODEL.parent / "modelsim.ini"), "work.tb_uart_download",
                 "-do", "run -all; quit -f"]): raise SystemExit(1)
if run("vlog_adapter", [str(MODEL / "vlog.exe"), "-sv", "-work", str(WORK / "work"),
                         str(ROOT / "source/soc/axi32_loader_write_adapter.v"),
                         str(HERE / "tb_axi32_loader_write_adapter.sv")]): raise SystemExit(1)
if run("vsim_adapter", [str(MODEL / "vsim.exe"), "-batch", "-modelsimini",
                         str(MODEL.parent / "modelsim.ini"), "work.tb_axi32_loader_write_adapter",
                         "-do", "run -all; quit -f"]): raise SystemExit(1)
transcript = (WORK / "vsim.log").read_text(encoding="utf-8", errors="replace")
adapter_transcript = (WORK / "vsim_adapter.log").read_text(encoding="utf-8", errors="replace")
result = {"time_utc": datetime.now(timezone.utc).isoformat(),
          "success": all(x["exit_code"] == 0 for x in stages) and
                     "UART_DOWNLOAD_PASS" in transcript and
                     "UART_DOWNLOAD_FAIL" not in transcript and
                     "UART_DOWNLOAD_ADAPTER_PASS" in adapter_transcript and
                     "UART_DOWNLOAD_FAIL" not in adapter_transcript,
          "scope": "921600 8N1 UART loader, normal RX transparency, CRC-safe 64 KiB Boot SRAM writes, AXI loader adapter",
          "stages": stages,
          "markers": re.findall(r"^# UART_DOWNLOAD_.*", transcript + "\n" + adapter_transcript, re.M)}
(HERE / "SIMULATION_RESULTS.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
print(json.dumps(result, indent=2))
raise SystemExit(0 if result["success"] else 1)
