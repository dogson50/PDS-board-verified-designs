#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/.build/int8-custom"
export PATH="${RISCV_TOOLCHAIN_BIN:-$HOME/.local/riscv-tools/usr/bin}:$PATH"
PYTHONPATH="$ROOT/.build/model-python" python3 "$ROOT/verification/int8_custom/export_fixture.py"
for workload in 0 1 2 3; do
    for backend in 0 1 2; do
        elf="$OUT/w${workload}-b${backend}.elf"
        riscv64-unknown-elf-gcc -march=rv32im_zicsr_zifencei -mabi=ilp32 -O2 \
            -mcmodel=medany -mno-relax -ffreestanding -fno-builtin -nostdlib -nostartfiles \
            -ffunction-sections -fdata-sections -Wl,--gc-sections,--no-relax,--build-id=none \
            -I"$OUT" -DWORKLOAD="$workload" -DBACKEND="$backend" \
            -T"$ROOT/verification/ai_model/link_micro_speech.ld" \
            "$ROOT/verification/coremark/start.S" "$ROOT/verification/int8_custom/bench.c" -lgcc -o "$elf"
        riscv64-unknown-elf-size "$elf"
        riscv64-unknown-elf-objdump -d "$elf" > "${elf%.elf}.dump"
    done
done
for enabled in 0 1; do
    riscv64-unknown-elf-gcc -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles \
        -mno-relax -Wl,--no-relax,--build-id=none -DEXPECT_CUSTOM_DOT4="$enabled" \
        -T"$ROOT/verification/ai_model/link_micro_speech.ld" \
        "$ROOT/verification/int8_custom/contract.S" -o "$OUT/contract-$enabled.elf"
done
