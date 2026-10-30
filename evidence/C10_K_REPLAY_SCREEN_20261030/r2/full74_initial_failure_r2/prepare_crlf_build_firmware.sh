#!/usr/bin/env bash
set -euo pipefail

ROOT="/mnt/a/PDS-D750-175-camera-touch"
PACKAGE="${ROOT}/evidence/c10_firmware_build_20261029_r16/source"
DEMO="${PACKAGE}/software/freertos_demo"
FAT="${PACKAGE}/software/fatfs_cn"
: "${C10_FIRMWARE_OUT:?Set C10_FIRMWARE_OUT to a new isolated output directory}"
OUT="$(realpath -m -- "${C10_FIRMWARE_OUT}")"
CC="${RISCV_CC:-riscv64-unknown-elf-gcc}"
OBJCOPY="${RISCV_OBJCOPY:-riscv64-unknown-elf-objcopy}"

if [[ -e "${OUT}" ]]; then
  echo "Refusing to overwrite an existing firmware result: ${OUT}" >&2
  exit 1
fi
mkdir -p "${OUT}"
MODE="${C10_RUN_MODE:-GOLDEN_TEST}"
PRELOAD="${C10_SIM_ONLY_PRELOADED:-0}"
[[ "${MODE}" == GOLDEN_TEST || "${MODE}" == INFERENCE_RUN ]] || exit 2
[[ "${PRELOAD}" == 0 || "${PRELOAD}" == 1 ]] || exit 2
SW="${ROOT}/designs/v0.6.0-d750-175-camera-touch-integration/software"
# Keep the frozen UI snapshot unchanged. All filesystem access stays in its
# existing storage task; only add the C10 load hook at its completion boundary.
python3 - "${DEMO}/app/storage_service.c" "${OUT}/storage_service.c" <<'PY'
import pathlib, sys
text = pathlib.Path(sys.argv[1]).read_text()
assert text.count('#include "storage_service.h"') == 1
assert text.count('\ndone:\n') == 1
text = text.replace('#include "storage_service.h"', '#include "storage_service.h"\n#include "npu_service.h"')
text = text.replace('\ndone:\n', '\ndone:\n    soc_npu_load_payload();\n')
pathlib.Path(sys.argv[2]).write_text(text)
PY

common=(
  -march=rv32im_zicsr -mabi=ilp32 -mno-relax -mno-save-restore
  -ffreestanding -fno-builtin -fno-pic -fno-pie -msmall-data-limit=0
  -O3 -flto -g -Wall -Wextra -ffunction-sections -fdata-sections -fno-common
  -DC10_RUN_MODE="${MODE}" -DC10_SIM_ONLY_PRELOADED="${PRELOAD}"
  -nostdlib -nostartfiles -nodefaultlibs
  -include "${DEMO}/FreeRTOSConfig.h"
  -I "${SW}" -I "${DEMO}" -I "${DEMO}/include" -I "${DEMO}/app"
  -I "${DEMO}/benchmark" -I "${DEMO}/benchmark/coremark"
  -I "${FAT}/drivers" -I "${FAT}/include" -I "${FAT}/fs/fatfs" -I "${DEMO}/port"
  -I "${DEMO}/FreeRTOS-Kernel/include" -I "${DEMO}/FreeRTOS-Kernel/portable/GCC/RISC-V"
  -I /usr/include/newlib
  -DITERATIONS=0 -DTOTAL_DATA_SIZE=2000
  -T "${DEMO}/linker.ld"
  -Wl,--gc-sections,--no-relax,--build-id=none,-Map="${OUT}/freertos_demo.map"
)

system_sources=(
  "${DEMO}/startup/start.S" "${DEMO}/app/main.c" "${DEMO}/app/console.c"
  "${DEMO}/app/gt911.c" "${DEMO}/app/lcd_service.c" "${OUT}/storage_service.c"
  "${DEMO}/app/xingshu_ui.c" "${DEMO}/app/benchmark_service.c"
  "/mnt/a/PDS-D750-p125-c10-integration-20261028/experiments/k_replay_r1/full74/npu_service.c"
  "${ROOT}/designs/v0.6.0-d750-175-camera-touch-integration/software/c10_payload.c"
  "${FAT}/drivers/sdio.c" "${FAT}/runtime/memory.c" "${FAT}/fs/fatfs/diskio.c"
  "${FAT}/fs/fatfs/ff.c" "${FAT}/fs/fatfs/ffsystem.c"
  "${DEMO}/FreeRTOS-Kernel/tasks.c" "${DEMO}/FreeRTOS-Kernel/list.c"
  "${DEMO}/port/port.c" "${DEMO}/port/portASM.S"
)

benchmark_sources=(
  "${DEMO}/benchmark/core_main_entry.c" "${DEMO}/benchmark/core_portme.c"
  "${DEMO}/benchmark/ee_printf.c" "${DEMO}/benchmark/coremark/core_list_join.c"
  "${DEMO}/benchmark/coremark/core_matrix.c" "${DEMO}/benchmark/coremark/core_state.c"
  "${DEMO}/benchmark/coremark/core_util.c"
)
benchmark_flags=("${common[@]}" -O3 -fno-lto -finline-functions -finline-limit=1000 -funroll-loops -funroll-all-loops)
benchmark_objects=()
for source in "${benchmark_sources[@]}"; do
  object="${OUT}/$(basename "${source%.*}").o"
  "${CC}" "${benchmark_flags[@]}" -c "${source}" -o "${object}"
  benchmark_objects+=("${object}")
done

elf="${OUT}/freertos_demo.elf"
"${CC}" "${common[@]}" "${system_sources[@]}" "${benchmark_objects[@]}" -lgcc -o "${elf}"
"${OBJCOPY}" -O binary "${elf}" "${OUT}/freertos_demo.app.bin"

# Reuse the established XSFWDDR1 packager with temporary Ubuntu tool aliases.
ln -sf "$(command -v "${CC}")" "${OUT}/riscv-none-elf-gcc.exe"
ln -sf "$(command -v "${OBJCOPY}")" "${OUT}/riscv-none-elf-objcopy.exe"
python3 "${PACKAGE}/tools/package_firmware.py" "${OUT}" "${OUT}"

sha256sum "${elf}" "${OUT}/freertos_demo.app.bin" "${OUT}/freertos_demo.bin" \
  > "${OUT}/SHA256SUMS"
python3 - "${ROOT}" "${OUT}" "${DEMO}" "${CC}" "${MODE}" "${PRELOAD}" <<'PY'
import hashlib
import json
import pathlib
import sys
import subprocess

root = pathlib.Path(sys.argv[1])
out = pathlib.Path(sys.argv[2])
demo = pathlib.Path(sys.argv[3])
def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

result = {
    "status": "BUILD_PASS_NOT_BOARD_TESTED",
    "qualification": "RISC_V_FREERTOS_BUILD_ONLY; current service and storage load hook; no RTL or board claim",
    "run_mode": sys.argv[5],
    "sim_only_preloaded": sys.argv[6] == "1",
    "cpu_nominal_hz": 125000000,
    "npu_nominal_hz": 50000000,
    "graph74_descriptors": 74,
    "toolchain": subprocess.check_output([sys.argv[4], "--version"], text=True).splitlines()[0],
    "c10_payload_source": str(root / "designs/v0.6.0-d750-175-camera-touch-integration/software/c10_payload.c"),
    "elf": {"path": str(out / "freertos_demo.elf"), "bytes": (out / "freertos_demo.elf").stat().st_size, "sha256": sha(out / "freertos_demo.elf")},
    "app_bin": {"path": str(out / "freertos_demo.app.bin"), "bytes": (out / "freertos_demo.app.bin").stat().st_size, "sha256": sha(out / "freertos_demo.app.bin")},
    "bundle": {"path": str(out / "freertos_demo.bin"), "bytes": (out / "freertos_demo.bin").stat().st_size, "sha256": sha(out / "freertos_demo.bin")},
    "payload_loader": "called_by_storage_task_unless_explicit_SIM_ONLY; task waits for full CRC readiness",
    "board_payload": "PENDING",
    "sim_full74": "PENDING_FOR_THIS_BINARY; frozen r17 is separate evidence",
    "input_sha256": {str(p): sha(p) for p in (
        root / "designs/v0.6.0-d750-175-camera-touch-integration/software/c10_payload.c",
        root / "designs/v0.6.0-d750-175-camera-touch-integration/software/c10_payload.h",
        root / "designs/v0.6.0-d750-175-camera-touch-integration/software/c10_model_segments.h",
        pathlib.Path("/mnt/a/PDS-D750-p125-c10-integration-20261028/experiments/k_replay_r1/full74/npu_service.c"),
        root / "designs/v0.6.0-d750-175-camera-touch-integration/software/npu_service.h",
        root / "designs/v0.6.0-d750-175-camera-touch-integration/software/graph74.h",
        out / "storage_service.c", demo / "linker.ld")},
    "reproduction": "C10_FIRMWARE_OUT=<new-directory> bash tests/c10_payload_host/build_firmware_wsl.sh"
}
(out / "C10_FIRMWARE_BUILD_RESULT.json").write_text(json.dumps(result, indent=2) + "\n")
print(json.dumps(result, indent=2))
PY
