#!/usr/bin/env python3
"""Run subsystem regressions against the exact frozen PDS RTL inputs."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import stat
import subprocess
import sys
from datetime import datetime
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--modelsim", type=Path, default=Path("A:/modletech64_2020.4/win64"))
    parser.add_argument("--output", type=Path, help="new evidence directory for this attempt")
    parser.add_argument("--library-dir", type=Path, help="reuse a library with the identical frozen input manifest")
    parser.add_argument("--cpu-image", type=Path, help="SRAM memh for a fresh board firmware regression")
    parser.add_argument("--uart-loader-bin", type=Path, help="load a packaged image through the real921600 UART from the frozen GUI Boot")
    parser.add_argument("--ddr-gui-bundle", type=Path, help="exercise the compiled XSFWDDR1 GUI through both UART loading stages")
    parser.add_argument("--ddr-gui-transport", choices=("uart", "preload", "direct"), default="uart",
                        help="preload bulk DDR model bytes, retaining real SRAM UART loading, XSD1 edge packets and whole-image CRC")
    parser.add_argument("--simulation-timeout-seconds", type=int, default=600)
    parser.add_argument("--cpu-fill-word", type=lambda value: int(value, 0),
                        help="diagnostic initialization of unused 64KiB SRAM words; production RTL unchanged")
    parser.add_argument("--case", action="append", choices=("endpoint", "npu_soc", "cpu_npu", "shared_dma", "video_dma"))
    parser.add_argument("--cpu-timeout-cycles", type=int, default=2000000)
    parser.add_argument("--cpu-trace-start", type=int, help="first cycle of a bounded D420 diagnostic trace")
    parser.add_argument("--cpu-trace-cycles", type=int, default=80)
    args = parser.parse_args()
    if args.ddr_gui_bundle and (args.uart_loader_bin or args.cpu_image or args.cpu_fill_word is not None or args.library_dir):
        parser.error("DDR GUI mode needs a fresh library and the exact frozen Boot image")
    if args.ddr_gui_transport != "uart" and not args.ddr_gui_bundle:
        parser.error("DDR GUI transport requires --ddr-gui-bundle")
    if args.uart_loader_bin and (args.cpu_image or args.cpu_fill_word is not None):
        parser.error("UART loader mode starts from the exact frozen Boot image; no diagnostic prefill")
    candidate = args.candidate.resolve()
    manifest = json.loads((candidate / "INPUT_MANIFEST.json").read_text(encoding="utf-8-sig"))
    cpu_hz = int(manifest["cpu_hz"])
    if cpu_hz not in (125000000, 150000000):
        raise ValueError("unsupported frozen CPU frequency")
    half_period = f"{500000000 / cpu_hz:.6f}"
    stage = candidate / "input/project"
    snapshot = stage / "snapshot"
    evidence = args.output.resolve() if args.output else candidate / "sim"
    evidence.mkdir(parents=True, exist_ok=False)
    if args.ddr_gui_bundle:
        historical_tools = Path(__file__).resolve().parents[2] / "v0.5.0-d750-lcd-touch-freertos-o3/tools"
        sys.path.insert(0, str(historical_tools))
        from package_firmware import parse_bundle
        loader, application_address, application = parse_bundle(args.ddr_gui_bundle.read_bytes())
        args.uart_loader_bin = evidence / "staged_sram.bin"
        args.uart_loader_bin.write_bytes(bytes(0x2000) + loader)
        (evidence / "staged_application.bin").write_bytes(application)
    source_files = []
    for line in (candidate / "synth.tcl").read_text(encoding="utf-8").splitlines():
        match = re.match(r"add_design \{([^}]+)\}", line)
        if match and Path(match[1]).suffix in (".v", ".sv"):
            path = Path(match[1])
            relative = path.relative_to(stage).as_posix()
            selected = ("snapshot/npu/", "snapshot/source/cpu/", "snapshot/source/d2el/",
                        "snapshot/source/soc/", "snapshot/source/uart/", "snapshot/source/sd/",
                        "snapshot/source/cdc/", "imports/b044/ddr/")
            if relative.startswith(selected) or relative == "snapshot/source/ethernet/async_fifo_gray.v":
                source_files.append(path)
    # Only the testbench configuration changes: production RTL is immutable.
    cpu_tb = (snapshot / "npu/tests/tb_cpu_npu_dma0.sv").read_text(encoding="utf-8")
    cpu_tb = cpu_tb.replace("module tb_cpu_npu_dma0;", "module tb_cpu_npu_soc150;")
    cpu_tb = cpu_tb.replace("U_HALF=2.5", "U_HALF=" + half_period)
    cpu_tb = cpu_tb.replace("200_000_000", f"{cpu_hz:_}")
    if args.ddr_gui_bundle and args.ddr_gui_transport == "direct":
        entry = evidence / "gui_direct_entry.memh"
        entry.write_text("00000000\n" * 2048 + "843002b7\n00028067\n" +
                         "00000000\n" * (16384 - 2050), encoding="ascii")
        cpu_tb = cpu_tb.replace('"npu/tests/cpu_npu.memh"', '"' + entry.as_posix() + '"')
        direct = Path(__file__).with_name("cpu_gui_direct.svh").read_text(encoding="utf-8")
        direct = direct.replace("DIRECT_APPLICATION_BYTES", str(len(application)))
        direct = direct.replace("DIRECT_APPLICATION_PATH", (evidence / "staged_application.bin").as_posix())
        cpu_tb = cpu_tb.replace(" cpu_ddr_storage_subsystem #(", direct + "\n cpu_ddr_storage_subsystem #(", 1)
        start = cpu_tb.index("  if(shared_result===")
        end = cpu_tb.index("  if(cycles>2000000)", start)
        cpu_tb = cpu_tb[:start] + cpu_tb[end:]
    elif args.uart_loader_bin:
        boot = stage / "snapshot/source/soc/boot_image.memh"
        cpu_tb = cpu_tb.replace('"npu/tests/cpu_npu.memh"', '"' + boot.as_posix() + '"')
        if cpu_tb.count(".uart_rxd_i(1'b1)") != 1:
            raise ValueError("unexpected UART fixture")
        cpu_tb = cpu_tb.replace(".uart_rxd_i(1'b1)", ".uart_rxd_i(loader_rx)")
        uart = Path(__file__).with_name("cpu_npu_uart_loader.svh").read_text(encoding="utf-8")
        uart = uart.replace("LOADER_DIVISOR=150000000/921600", f"LOADER_DIVISOR={cpu_hz}/921600")
        uart = uart.replace("LOADER_BINARY_PATH", args.uart_loader_bin.resolve().as_posix())
        uart = uart.replace("LOADER_BINARY_BYTES", str(args.uart_loader_bin.stat().st_size))
        if args.ddr_gui_bundle:
            staged = Path(__file__).with_name("cpu_uart_ddr_gui.svh").read_text(encoding="utf-8")
            staged = staged.replace("GUI_APPLICATION_PATH", (evidence / "staged_application.bin").as_posix())
            staged = staged.replace("GUI_APPLICATION_BYTES", str(len(application)))
            staged = staged.replace("GUI_APPLICATION_ADDRESS", f"32'h{application_address:08x}")
            staged = staged.replace("GUI_BULK_PRELOAD", "1" if args.ddr_gui_transport == "preload" else "0")
            uart = uart.replace('$display("UART_RUN_HANDOFF_PASS");',
                                '$display("UART_RUN_HANDOFF_PASS");\n    gui_load_application();')
            uart += "\n" + staged
            # The old result address is now GUI text/data in the 1MiB RAM model.
            # GUI progress is checked through its actual UART and fetch activity.
            start = cpu_tb.index("  if(shared_result===")
            end = cpu_tb.index("  if(cycles>2000000)", start)
            cpu_tb = cpu_tb[:start] + cpu_tb[end:]
        cpu_tb = cpu_tb.replace(" cpu_ddr_storage_subsystem #(", uart + "\n cpu_ddr_storage_subsystem #(", 1)
    if args.cpu_image:
        image = args.cpu_image.resolve()
        if args.cpu_fill_word is not None:
            if not 0 <= args.cpu_fill_word <= 0xffffffff:
                parser.error("CPU fill word must fit uint32")
            image = evidence / "diagnostic_sram.memh"
            image.write_text((f"{args.cpu_fill_word:08x}\n" * 16384) +
                             args.cpu_image.read_text(encoding="ascii"), encoding="ascii")
        cpu_tb = cpu_tb.replace('"npu/tests/cpu_npu.memh"', '"' + image.as_posix() + '"')
    cpu_tb = cpu_tb.replace("cycles>2000000", "cycles>" + str(args.cpu_timeout_cycles))
    if args.cpu_trace_start is not None:
        trace = Path(__file__).with_name("cpu_d420_trace.svh").read_text(encoding="utf-8")
        trace = trace.replace("TRACE_FIRST", str(args.cpu_trace_start))
        trace = trace.replace("TRACE_LAST", str(args.cpu_trace_start + args.cpu_trace_cycles))
        cpu_tb = cpu_tb.replace("endmodule", trace + "\nendmodule")
    (evidence / "tb_cpu_npu_soc150.sv").write_text(cpu_tb, encoding="utf-8")
    tests = [snapshot / "npu/tests" / name for name in (
        "npu_dma_model.sv", "shared_dma_fixture.sv", "tb_npu_endpoint_model.sv",
        "tb_npu_soc.sv", "tb_shared_dma.sv", "dma_axi_bram_tb.sv")]
    tests.append(evidence / "tb_cpu_npu_soc150.sv")
    include_dirs = [snapshot / "source" / name for name in ("cpu/core", "soc", "ethernet")]
    filelist = ["+incdir+" + path.as_posix() for path in include_dirs]
    filelist += [path.as_posix() for path in source_files + tests]
    (evidence / "sources.f").write_text("\n".join(filelist) + "\n", encoding="utf-8")

    def run(tool: str, options: list[str], log: str, timeout: int = 300) -> tuple[int, str]:
        with (evidence / log).open("w", encoding="utf-8") as stream:
            process = subprocess.Popen([str(args.modelsim / tool)] + options, cwd=snapshot,
                                       stdout=stream, stderr=subprocess.STDOUT)
            try:
                code = process.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)
                process.wait(timeout=30)
                stream.write("\nRUNNER_TIMEOUT: process tree stopped after execution deadline\n")
                code = 124
        return code, (evidence / log).read_text(encoding="utf-8", errors="replace")

    library = evidence / "work"
    ini = evidence / "modelsim.ini"
    if args.library_dir:
        previous = json.loads((args.library_dir / "RESULT.json").read_text(encoding="utf-8"))
        manifest_hash = hashlib.sha256((candidate / "INPUT_MANIFEST.json").read_bytes()).hexdigest()
        if previous["input_manifest_sha256"] != manifest_hash or not previous["passed"]:
            raise ValueError("refusing to reuse a failed or different frozen RTL library")
        ini = args.library_dir.resolve() / "modelsim.ini"
    else:
        shutil.copy2(args.modelsim.parent / "modelsim.ini", ini)
        ini.chmod(stat.S_IREAD | stat.S_IWRITE)
        code, output = run("vlib.exe", [library.as_posix()], "vlib.log")
        if code:
            raise RuntimeError(output)
        code, output = run("vmap.exe", ["-modelsimini", ini.as_posix(), "work", library.as_posix()], "vmap.log")
        if code:
            raise RuntimeError(output)
    compile_inputs = (["+incdir+" + path.as_posix() for path in include_dirs] +
                      [str(evidence / "tb_cpu_npu_soc150.sv")]) if args.library_dir else ["-f", (evidence / "sources.f").as_posix()]
    code, output = run("vlog.exe", ["-quiet", "-sv", "-modelsimini", ini.as_posix(),
                                    "-work", "work"] + compile_inputs, "compile.log")
    if code:
        raise RuntimeError(output[-6000:])
    cases = [
        ("endpoint", "tb_npu_endpoint_model", "NPU_ENDPOINT_PASS", []),
        ("npu_soc", "tb_npu_soc", "NPU_SOC_PASS", ["-gU_HALF=" + half_period]),
        ("cpu_npu", "tb_cpu_npu_soc150", "CPU_NPU_PASS", []),
        ("shared_dma", "tb_shared_dma", "SHARED_DMA_PASS", ["-gU_HALF=" + half_period]),
        ("video_dma", "dma_axi_bram_tb", "DMA_AXI_BRAM_TB PASS", []),
    ]
    if args.case:
        cases = [case for case in cases if case[0] in args.case]
    if args.ddr_gui_bundle:
        cases = [("cpu_npu", "tb_cpu_npu_soc150",
                  "GUI_DIRECT_BOOT_PASS" if args.ddr_gui_transport == "direct" else "GUI_DDR_BOOT_PASS", [])]
    results = []
    for name, top, marker, options in cases:
        code, output = run("vsim.exe", ["-batch", "-quiet", "-modelsimini", ini.as_posix(),
                                       "work." + top] + options +
                           ["-do", "onerror {quit -code 2}; run -all; quit -code 0"], name + ".log", args.simulation_timeout_seconds)
        bad = re.search(r"\*\* (?:Fatal|Error)|Failed to open readmem|Cannot open specified data|RUNNER_TIMEOUT", output)
        passed = code == 0 and marker in output and not bad
        if args.uart_loader_bin and args.ddr_gui_transport != "direct" and name == "cpu_npu":
            passed = passed and all(token in output for token in
                ("UART_GUI_BOOT_HANDOFF_PASS", "UART_SRAM_IMAGE_PASS", "UART_RUN_HANDOFF_PASS"))
        result = {"name": name, "status": "PASS" if passed else "FAIL", "exit_code": code,
                  "log": name + ".log", "markers": [line for line in output.splitlines() if marker in line],
                  "warning_counts": re.findall(r"Errors: \d+, Warnings: \d+", output),
                  "failure": bad.group(0) if bad else None}
        results.append(result)
        print(json.dumps(result), flush=True)
        report = {"updated_at": datetime.now().astimezone().isoformat(), "candidate": str(candidate),
                  "cpu_nominal_hz": cpu_hz,
                  "reused_library": str(ini) if args.library_dir else None,
                  "input_manifest_sha256": hashlib.sha256((candidate / "INPUT_MANIFEST.json").read_bytes()).hexdigest(),
                  "cpu_image_sha256": hashlib.sha256(args.cpu_image.read_bytes()).hexdigest() if args.cpu_image else None,
                  "diagnostic_cpu_fill_word": args.cpu_fill_word,
                  "uart_loader_bin_sha256": hashlib.sha256(args.uart_loader_bin.read_bytes()).hexdigest() if args.uart_loader_bin else None,
                  "uart_loader_boot": ("NOT_TESTED_DIRECT_DDR_ENTRY" if args.ddr_gui_transport == "direct" else
                                       "exact frozen GUI image; actual serial RX and byte AXI writes; no prefill") if args.uart_loader_bin else None,
                  "ddr_gui_bundle_sha256": hashlib.sha256(args.ddr_gui_bundle.read_bytes()).hexdigest() if args.ddr_gui_bundle else None,
                  "ddr_gui_transport": args.ddr_gui_transport if args.ddr_gui_bundle else None,
                  "ddr_gui_scope": ("Direct DDR model entry; real CPU executes GUI/NPU initialization, MMIO LUT/coefficient readiness and scheduler entry. NO UART/CRC transport or OS NPU task/ISR coverage."
                                    if args.ddr_gui_transport == "direct" else
                                    (("Bulk application preloaded in DDR model; actual SRAM UART loading, XSD1 first/last packet, CPU whole-image CRC, "
                                     if args.ddr_gui_transport == "preload" else "Actual full UART/XSD1 transfer and CPU whole-image CRC, ") +
                                    "cached DDR execution and FreeRTOS scheduler entry; no LCD/GT911/card model or complete SoC/board claim")) if args.ddr_gui_bundle else None,
                  "scope": "Subsystem RTL; AXI RAM model replaces physical DDR. No board or complete SoC claim.",
                  "tests": results, "passed": len(results) == len(cases) and all(x["status"] == "PASS" for x in results)}
        (evidence / "RESULT.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return 0 if all(x["status"] == "PASS" for x in results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
