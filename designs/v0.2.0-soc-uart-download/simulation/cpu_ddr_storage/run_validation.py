import json, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PDS = Path(r"D:\pango\PDS_2025.2-ads\bin\pds_shell.exe")
OUT = ROOT / "validation" / "cpu_ddr_storage"
CPU = ROOT / "source" / "cpu" / "cpu_subsystem.f"
SOC = [ROOT / "source/soc/soc_address_map.vh", ROOT / "source/soc/soc_boot_sram.v", ROOT / "source/soc/axi32_dma_axis_adapter.v", ROOT / "source/soc/axi32_loader_write_adapter.v", ROOT / "source/soc/soc_axi_addr_decoder.v", ROOT / "source/soc/soc_axi_master_mux.v", ROOT / "source/soc/Imemory_subsystem.v", ROOT / "source/soc/Dmemory_subsystem.v", ROOT / "source/soc/soc_interconnect.v", ROOT / "source/soc/cpu_ddr_storage_subsystem.v", ROOT / "source/uart/uart_rx_phy.v", ROOT / "source/uart/uart_tx_phy.v", ROOT / "source/uart/uart_tx_arbiter.v", ROOT / "source/uart/uart_remote_entry.v", ROOT / "source/uart/uart_loader.v", ROOT / "source/uart/soc_uart_axi.v"]
def compile_pds():
    work = OUT / "pds_cpu_ddr_storage"
    work.mkdir(parents=True, exist_ok=True)
    sources = [ROOT / p for p in CPU.read_text(encoding="utf-8").splitlines() if p and not p.startswith("+")]
    sources += SOC
    tcl = OUT / "compile_cpu_ddr_storage.tcl"
    lines = ["set __done 0", "set_arch -family Logos2 -device PG2L200H -package FBB676 -speedgrade -6"]
    for src in sources: lines.append("add_design {%s}" % src.as_posix())
    lines += ["compile -top_module cpu_ddr_storage_subsystem -verilog_standard Verilog_2001 -include_path {%s %s}" % ((ROOT/"source/cpu/core").as_posix(), (ROOT/"source/soc").as_posix()), "puts \"CPU_DDR_STORAGE_COMPILE_DONE\"", "set __done 1"]
    tcl.write_text("\n".join(lines)+"\n", encoding="utf-8")
    log = OUT / "compile_console.log"
    with log.open("w", encoding="utf-8") as f:
        p = subprocess.run([str(PDS), "-file", str(tcl), "-work_dir", str(work), "-project_name", "check_cpu_ddr_storage"], cwd=work, stdout=f, stderr=subprocess.STDOUT, timeout=300)
    text = log.read_text(encoding="utf-8", errors="replace")
    result = {"success": p.returncode == 0 and "CPU_DDR_STORAGE_COMPILE_DONE" in text and "Action Compile: Export DB successfully." in text and "^E:" not in text, "exit_code": p.returncode, "log": str(log.relative_to(ROOT)), "source_count": len(sources)}
    (OUT/"COMPILE_RESULTS.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    print(json.dumps(result, indent=2))
    return result["success"]
def sim():
    model = Path(r"D:\modeltech64_2020.4\win64")
    work = OUT / "sim_work"
    work.mkdir(parents=True, exist_ok=True)
    stages=[]
    commands=[
        [str(model/"vlib.exe"), "work"],
        [str(model/"vlog.exe"), "-sv", "-work", str(work/"work"), str(ROOT/"source/soc/ddr_shared_interconnect.v"), str(OUT/"tb_ddr_shared_interconnect.sv")],
        [str(model/"vsim.exe"), "-batch", "-modelsimini", r"D:\modeltech64_2020.4\modelsim.ini", "work.tb_ddr_shared_interconnect", "-do", "run -all; quit -f"],
    ]
    for idx,cmd in enumerate(commands):
        cwd=work if idx<2 else work
        if idx==0: cwd=work
        p=subprocess.run(cmd,cwd=cwd,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
        (OUT/("sim_stage_%d.log"%idx)).write_text(p.stdout,encoding="utf-8")
        stages.append({"stage":idx,"exit_code":p.returncode})
    text=(OUT/"sim_stage_2.log").read_text(encoding="utf-8",errors="replace")
    result={"success":all(s["exit_code"]==0 for s in stages) and "DDR_SHARED_INTERCONNECT_PASS" in text,"stages":stages,"marker":"DDR_SHARED_INTERCONNECT_PASS"}
    (OUT/"SIMULATION_RESULTS.json").write_text(json.dumps(result,indent=2),encoding="utf-8")
    print(json.dumps(result,indent=2))
    return result["success"]
if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in ("pds", "sim"):
        raise SystemExit("usage: run_validation.py {pds|sim}")
    if sys.argv[1] == "pds":
        raise SystemExit(0 if compile_pds() else 1)
    # The old shared-interconnect simulation is retained as a historical
    # artifact; current CPU DDR validation is the DMA R3/R2/W1 AXIS test.
    raise SystemExit(subprocess.call([sys.executable, str(OUT / "run_axis_integration.py")]))
