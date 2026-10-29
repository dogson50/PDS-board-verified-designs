#!/usr/bin/env python3
"""Freeze and build a clock-matched GUI without editing the verified LCD tree."""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
from datetime import datetime
from pathlib import Path


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def replace_once(path: Path, old: str, new: str) -> None:
    source = path.read_text(encoding="utf-8-sig")
    if source.count(old) != 1:
        raise ValueError(f"unexpected historical source: {path.name}: {old!r}")
    path.write_text(source.replace(old, new), encoding="utf-8")


def prepare(output: Path, cpu_hz: int, npu_start_delay_ms: int = 1000) -> None:
    if npu_start_delay_ms < 0 or npu_start_delay_ms > 60000:
        raise ValueError("NPU start delay must be between 0 and 60000 ms")
    historical = Path(__file__).resolve().parents[2] / "v0.5.0-d750-lcd-touch-freertos-o3"
    output.mkdir(parents=True, exist_ok=False)
    source = output / "source"
    demo = source / "software/freertos_demo"
    original_demo = historical / "software/freertos_demo"
    for folder in ("app", "benchmark", "include", "port", "startup"):
        shutil.copytree(original_demo / folder, demo / folder)
    for name in ("FreeRTOSConfig.h", "linker.ld"):
        shutil.copy2(original_demo / name, demo / name)
    kernel = demo / "FreeRTOS-Kernel"
    kernel.mkdir()
    for name in ("tasks.c", "list.c", "LICENSE.md"):
        shutil.copy2(original_demo / "FreeRTOS-Kernel" / name, kernel / name)
    for folder in ("include", "portable/GCC/RISC-V"):
        shutil.copytree(original_demo / "FreeRTOS-Kernel" / folder, kernel / folder)
    for folder in ("drivers", "include", "fs/fatfs", "runtime"):
        shutil.copytree(historical / "software/fatfs_cn" / folder,
                        source / "software/fatfs_cn" / folder)
    for relative in ("tasks/build_freertos_demo.ps1", "tools/package_firmware.py", "tools/uart_download.py"):
        target = source / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(historical / relative, target)
    before = {p.relative_to(source).as_posix(): digest(p) for p in source.rglob("*") if p.is_file()}
    config = demo / "FreeRTOSConfig.h"
    replace_once(config, "( 170000000UL )", f"( {cpu_hz}UL )")
    for old, new in (("at 170 MHz.", f"at {cpu_hz // 1000000} MHz."),
                     ("same 170 MHz", f"same {cpu_hz // 1000000} MHz")):
        replace_once(config, old, new)
    replace_once(demo / "app/benchmark_service.c", "cpu_hz=0a21fe80",
                 f"cpu_hz={cpu_hz:08x}")
    lcd = demo / "app/lcd_service.c"
    replace_once(lcd, "    LCD_WR = 0u;\n    LCD_WR = 1u;\n    LCD_CS = 1u;",
                 "    /* >=100ns software gaps; budget pad skew separately in STA. */\n"
                 "    delay_cycles((configCPU_CLOCK_HZ+9999999u)/10000000u);\n"
                 "    LCD_WR = 0u;\n"
                 "    delay_cycles((configCPU_CLOCK_HZ+9999999u)/10000000u);\n"
                 "    LCD_WR = 1u;\n"
                 "    delay_cycles((configCPU_CLOCK_HZ+9999999u)/10000000u);\n"
                 "    LCD_CS = 1u;")
    ui = demo / "app/xingshu_ui.c"
    for old, new in (
        ("FreeRTOS / NPU0", "FreeRTOS / NPU1"),
        ("CPU 170 MHz / GCC -O3", f"CPU {cpu_hz // 1000000} MHz / GCC -O3"),
        ('"170 MHz"', f'"{cpu_hz // 1000000} MHz"'),
        ('"NPU未启用"', '"NPU开启 / 独立校验"'),
        ("启动推理 / NPU未启用", "NPU模型界面待接入"),
        ("当前NPU关闭 / 未运行推理", "主机YuNet / NPU独立校验"),
        ("当前NPU后端未启用", "当前模型界面未接入"),
        ("当前显示版本NPU关闭", "NPU硬件另行实测"),
    ):
        replace_once(ui, old, new)
    for name in ("npu_service.c", "npu_service.h", "graph74.h", "c10_payload.c", "c10_payload.h"):
        shutil.copy2(Path(__file__).resolve().parents[1] / "software" / name, demo / "app" / name)
    shutil.copy2(Path(__file__).resolve().parents[1] /
                 "project/snapshot/source/soc/soc_address_map.h",
                 demo / "app/soc_address_map.h")
    replace_once(demo / "app/npu_service.c",
                 "    vTaskDelay(pdMS_TO_TICKS(1000u));",
                 f"    vTaskDelay(pdMS_TO_TICKS({npu_start_delay_ms}u));")
    for path in (demo / "app/main.c", demo / "app/gt911.c"):
        replace_once(path, '#include "benchmark_service.h"',
                     '#include "benchmark_service.h"\n#include "npu_service.h"')
    main = demo / "app/main.c"
    replace_once(main, "static StaticTask_t benchmark_tcb;",
                 "static StaticTask_t benchmark_tcb;\nstatic StaticTask_t npu_tcb;\n"
                 "static StackType_t npu_stack[384] __attribute__((section(\".ddr_bss\"),aligned(16)));" )
    replace_once(main, "    set_trap_vector();", "    set_trap_vector();\n    soc_npu_init();")
    replace_once(main, '    console_puts("FREERTOS_SCHEDULER_START\\r\\n");',
                 '    /* C10 bring-up must not wait behind the SD/FatFs loader,\n'
                 '     * which can legally poll a missing card for its bounded\n'
                 '     * timeout. The NPU task still blocks for its startup delay\n'
                 '     * and keeps all MMIO/DDR semantics unchanged. */\n'
                 '    configASSERT(xTaskCreateStatic(soc_npu_task, "npu", 384u, NULL, 3u, npu_stack, &npu_tcb) != NULL);\n'
                 '    console_puts("FREERTOS_SCHEDULER_START\\r\\n");')
    replace_once(demo / "app/gt911.c",
                 "        if ((pending & ~(SOC_IRQ_TOUCH | SOC_IRQ_UART_RX)) != 0u) {",
                 "        if (pending & SOC_IRQ_NPU) soc_npu_interrupt();\n"
                 "        if ((pending & ~(SOC_IRQ_TOUCH | SOC_IRQ_UART_RX | SOC_IRQ_NPU)) != 0u) {")
    build = source / "tasks/build_freertos_demo.ps1"
    replace_once(build, '    (Join-Path $DemoRoot "app\\main.c"),',
                 '    (Join-Path $DemoRoot "app\\main.c"),\n    (Join-Path $DemoRoot "app\\npu_service.c"),')
    replace_once(build, '    (Join-Path $DemoRoot "app\\npu_service.c"),',
                 '    (Join-Path $DemoRoot "app\\npu_service.c"),\n    (Join-Path $DemoRoot "app\\c10_payload.c"),')
    replace_once(build, "cpu_config_hz = 170000000", f"cpu_config_hz = {cpu_hz}")
    replace_once(build, "npu_enabled = $false", "npu_enabled = $true")
    replace_once(build, 'intended_bitstream = "D750_LCD_TOUCH.sbit"',
                 'intended_bitstream = "v0.6 SoC; bind the actual bitstream SHA256 before board testing"')
    report = {
        "created_at": datetime.now().astimezone().isoformat(),
        "status": "PREPARED_NOT_BUILT", "cpu_nominal_hz": cpu_hz, "enable_npu": True,
        "npu_start_delay_ms": npu_start_delay_ms,
        "scope": "Clock-matched LCD/GT911/FreeRTOS/CoreMark GUI; NPU arithmetic tested separately",
        "historical_source": str(historical), "historical_tree_modified": False,
        "hardware_verified": False, "github_push_allowed": False,
        "files": {p.relative_to(source).as_posix(): {
            "original_sha256": before.get(p.relative_to(source).as_posix()), "build_sha256": digest(p)
        } for p in source.rglob("*") if p.is_file()},
    }
    (output / "GUI_SOURCE_MANIFEST.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--cpu-hz", type=int, default=150000000)
    parser.add_argument("--npu-start-delay-ms", type=int, default=1000,
                        help="startup delay for the NPU task; use a short value only for SIM_ONLY diagnostics")
    parser.add_argument("--prepared", action="store_true", help="build an existing frozen source package")
    parser.add_argument("--toolchain", type=Path)
    args = parser.parse_args()
    if args.cpu_hz <= 0 or args.cpu_hz % 1000000:
        parser.error("GUI clock must be a positive whole MHz")
    output = args.output.resolve()
    if not args.prepared:
        prepare(output, args.cpu_hz, args.npu_start_delay_ms)
    manifest = json.loads((output / "GUI_SOURCE_MANIFEST.json").read_text(encoding="utf-8"))
    if manifest["cpu_nominal_hz"] != args.cpu_hz:
        raise ValueError("prepared GUI clock mismatch")
    if manifest.get("npu_start_delay_ms", 1000) != args.npu_start_delay_ms:
        raise ValueError("prepared NPU startup delay mismatch")
    for relative, record in manifest["files"].items():
        if digest(output / "source" / relative) != record["build_sha256"]:
            raise ValueError(f"frozen GUI input changed: {relative}")
    if args.toolchain:
        build = output / "source/tasks/build_freertos_demo.ps1"
        with (output / "build.log").open("w", encoding="utf-8") as stream:
            process = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                                      "-File", str(build), "-ToolchainBin", str(args.toolchain)],
                                     stdout=stream, stderr=subprocess.STDOUT, timeout=300)
        process.check_returncode()
        binary = output / "source/software/freertos_demo/build/freertos_demo.bin"
        result = {"status": "BUILD_PASS_NOT_BOARD_TESTED", "binary_sha256": digest(binary),
                  "binary": str(binary), "source_manifest_sha256": digest(output / "GUI_SOURCE_MANIFEST.json"),
                  "cpu_nominal_hz": args.cpu_hz, "enable_npu": True, "github_push_allowed": False}
        (output / "GUI_BUILD_RESULT.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(result, indent=2))
    else:
        print(f"Frozen GUI source: {output}; not built or board tested")


if __name__ == "__main__":
    main()
