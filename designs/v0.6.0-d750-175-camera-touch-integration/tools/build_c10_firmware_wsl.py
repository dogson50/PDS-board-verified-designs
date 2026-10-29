#!/usr/bin/env python3
"""Build the C10-enabled FreeRTOS package with the Ubuntu-A RISC-V toolchain.

The input directory is a frozen GUI source package produced by build_soc_gui.py.
This script keeps the V1 staged XSFWDDR1 loader format, while making the build
reproducible from WSL without depending on Windows PowerShell or a Windows
toolchain name.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
import subprocess
import zlib
from pathlib import Path


MAGIC = b"XSFWDDR1"
HEADER = struct.Struct("<8sIIIIII")
APP_ADDRESS = 0x84300000
APP_LIMIT = 0x40000
LOADER_LIMIT = 0xDC00


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(command: list[str], log: Path, timeout: int = 300) -> None:
    result = subprocess.run(command, text=True, capture_output=True, timeout=timeout)
    log.write_text(result.stdout + result.stderr, encoding="utf-8")
    if result.returncode:
        raise RuntimeError(f"command failed ({result.returncode}): {' '.join(command)}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--package", type=Path, required=True,
                    help="prepared package directory containing source/")
    ap.add_argument("--toolchain", default="riscv64-unknown-elf-gcc")
    ap.add_argument("--c-include", type=Path,
                    default=Path("/tmp/picolibc-c10/root/usr/lib/picolibc/riscv64-unknown-elf/include"),
                    help="target C headers extracted from picolibc (no host headers)")
    ap.add_argument("--cpu-hz", type=int, default=125000000)
    args = ap.parse_args()

    package = args.package.resolve()
    source = package / "source"
    demo = source / "software/freertos_demo"
    kernel = demo / "FreeRTOS-Kernel"
    fatfs = source / "software/fatfs_cn"
    build = demo / "build"
    build.mkdir(parents=True, exist_ok=True)
    bench_build = build / "benchmark_o3"
    bench_build.mkdir(parents=True, exist_ok=True)

    gcc = args.toolchain
    prefix = gcc.rsplit("gcc", 1)[0] if "gcc" in gcc else gcc
    objcopy = prefix + "objcopy"
    objdump = prefix + "objdump"
    readelf = prefix + "readelf"
    c_include = args.c_include.resolve()
    if not c_include.is_dir():
        raise RuntimeError(f"target C include directory is missing: {c_include}")

    common = [
        gcc, "-march=rv32im_zicsr", "-mabi=ilp32", "-mno-relax", "-mno-save-restore",
        "-ffreestanding", "-fno-builtin", "-fno-pic", "-fno-pie", "-msmall-data-limit=0",
        "-O3", "-flto", "-g", "-Wall", "-Wextra", "-ffunction-sections", "-fdata-sections",
        "-fno-common", "-include", str(demo / "FreeRTOSConfig.h"),
        "-nostdlib", "-nostartfiles", "-nodefaultlibs",
        "-I", str(demo), "-I", str(demo / "include"), "-I", str(demo / "app"),
        "-I", str(demo / "benchmark"), "-I", str(demo / "benchmark/coremark"),
        "-I", str(fatfs / "drivers"), "-I", str(fatfs / "include"),
        "-I", str(fatfs / "fs/fatfs"), "-I", str(demo / "port"),
        "-I", str(kernel / "include"), "-I", str(kernel / "portable/GCC/RISC-V"),
        "-isystem", str(c_include),
        "-T", str(demo / "linker.ld"), "-DITERATIONS=0", "-DTOTAL_DATA_SIZE=2000",
        "-Wl,--gc-sections,--no-relax,--build-id=none,-Map=" + str(build / "freertos_demo.map"),
    ]

    benchmark = [
        demo / "benchmark/core_main_entry.c", demo / "benchmark/core_portme.c",
        demo / "benchmark/ee_printf.c", demo / "benchmark/coremark/core_list_join.c",
        demo / "benchmark/coremark/core_matrix.c", demo / "benchmark/coremark/core_state.c",
        demo / "benchmark/coremark/core_util.c",
    ]
    benchmark_objects: list[Path] = []
    bench_flags = [x for x in common if x not in ("-O3", "-flto")]
    bench_flags += ["-O3", "-fno-lto", "-finline-functions", "-finline-limit=1000",
                    "-funroll-loops", "-funroll-all-loops"]
    for source_file in benchmark:
        obj = bench_build / (source_file.stem + ".o")
        run(bench_flags + ["-c", str(source_file), "-o", str(obj)],
            build / (source_file.stem + ".compile.log"))
        benchmark_objects.append(obj)

    system = [
        demo / "startup/start.S", demo / "app/main.c", demo / "app/console.c",
        demo / "app/gt911.c", demo / "app/lcd_service.c", demo / "app/storage_service.c",
        demo / "app/xingshu_ui.c", demo / "app/benchmark_service.c", demo / "app/npu_service.c",
        demo / "app/c10_payload.c",
        fatfs / "drivers/sdio.c", fatfs / "runtime/memory.c", fatfs / "fs/fatfs/diskio.c",
        fatfs / "fs/fatfs/ff.c", fatfs / "fs/fatfs/ffsystem.c",
        kernel / "tasks.c", kernel / "list.c", demo / "port/port.c", demo / "port/portASM.S",
    ]
    elf = build / "freertos_demo.elf"
    run(common + [str(x) for x in system] + [str(x) for x in benchmark_objects] + ["-lgcc", "-o", str(elf)],
        build / "freertos_demo.compile.log", timeout=600)
    app_bin = build / "freertos_demo.app.bin"
    run([objcopy, "-O", "binary", str(elf), str(app_bin)], build / "freertos_demo.objcopy.log")
    run([objdump, "-d", "-S", str(elf)], build / "freertos_demo.lst", timeout=60)
    run([readelf, "-S", "-l", str(elf)], build / "freertos_demo.elf_sections.log", timeout=60)

    raw = app_bin.read_bytes()
    if not 0 < len(raw) <= APP_LIMIT:
        raise RuntimeError(f"application size {len(raw)} exceeds 0x{APP_LIMIT:x}")
    (build / "ddr_image.h").write_text(
        "#include <stdint.h>\n#define APP_IMAGE_ADDRESS UINT32_C(0x84300000)\n"
        f"#define APP_IMAGE_BYTES {len(raw)}u\n#define APP_IMAGE_CRC32 UINT32_C(0x{zlib.crc32(raw):08x})\n",
        encoding="ascii")

    loader = build / "ddr_loader.elf"
    loader_cmd = [gcc, "-march=rv32im_zicsr_zifencei", "-mabi=ilp32", "-O3", "-mno-relax",
                  "-msmall-data-limit=0", "-ffreestanding", "-fno-builtin", "-fno-pic", "-fno-pie",
                  "-fno-stack-protector", "-nostdlib", "-nostartfiles", "-nodefaultlibs",
                  "-I", str(build), "-T", str(demo / "startup/ddr_loader.ld"),
                  "-Wl,--no-relax,--build-id=none,-Map=" + str(build / "ddr_loader.map"),
                  str(demo / "startup/ddr_entry.S"), str(demo / "startup/ddr_loader.c"), "-o", str(loader)]
    run(loader_cmd, build / "ddr_loader.compile.log", timeout=120)
    loader_bin = build / "ddr_loader.bin"
    run([objcopy, "-O", "binary", str(loader), str(loader_bin)], build / "ddr_loader.objcopy.log")
    loader_blob = loader_bin.read_bytes()
    if not 0 < len(loader_blob) <= LOADER_LIMIT:
        raise RuntimeError(f"loader size {len(loader_blob)} exceeds 0x{LOADER_LIMIT:x}")
    bundle = HEADER.pack(MAGIC, 1, len(loader_blob), APP_ADDRESS, len(raw),
                         zlib.crc32(loader_blob), zlib.crc32(raw)) + loader_blob + raw
    bundle_path = build / "freertos_demo.bin"
    bundle_path.write_bytes(bundle)
    memh = build / "freertos_demo.memh"
    padded = bundle + bytes((-len(bundle)) % 4)
    memh.write_text("@00000800\n" + "".join(
        f"{int.from_bytes(padded[i:i+4], 'little'):08x}\n" for i in range(0, len(padded), 4)), encoding="ascii")

    result = {
        "status": "BUILD_PASS_NOT_BOARD_TESTED",
        "cpu_nominal_hz": args.cpu_hz,
        "toolchain": subprocess.check_output([gcc, "--version"], text=True).splitlines()[0],
        "app_address": "0x84300000", "app_limit_bytes": APP_LIMIT,
        "app_bytes": len(raw), "app_sha256": sha256(app_bin),
        "loader_bytes": len(loader_blob), "loader_sha256": sha256(loader_bin),
        "bundle_bytes": len(bundle), "bundle_sha256": sha256(bundle_path),
        "bundle_format": "XSFWDDR1 staged UART loader + DDR application",
        "load_address": "0x00002000", "npu_enabled": True,
        "graph74_descriptors": 74,
        "dynamic_ddr_payload_loader": "API_COMPILED_NOT_INVOKED",
        "cache_maintenance_api": False,
        "address_contract": {
            "app_private_ddr": "0x84300000..0x8433ffff",
            "task_private_ddr": "0x84200000..0x8420ffff",
            "video_framebuffer": "0x80000000..0x83ffffff (existing V1 contract)",
            "npu_graph_payload_offsets": "0x00400000..0x06d06800 (translated C10 payload windows)",
            "npu_graph_payload_local": "0x10400000..0x16d06800",
            "npu_graph_payload_cpu_uncached": "0x90400000..0x96d06800",
            "overlap_domain": "translated physical DDR-local addresses",
            "overlap": False,
            "payload_map_self_check": "compiled; runtime marker emitted by soc_npu_init",
        },
        "files": {p.name: sha256(p) for p in (elf, app_bin, loader, loader_bin, bundle_path, memh)},
    }
    (package / "C10_FIRMWARE_BUILD_RESULT.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
