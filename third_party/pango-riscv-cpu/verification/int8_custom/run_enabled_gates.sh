#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export PATH="${RISCV_TOOLCHAIN_BIN:-$HOME/.local/riscv-tools/usr/bin}:$PATH"
export VERILATE_PARAMS='--trace -GENABLE_CUSTOM_DOT4=1'
bash "$ROOT/verification/riscv_tests/run_wsl_regression.sh"
cd "$ROOT/top_tcm_axi/tb"
ENABLE_WAVES=no ./build/test.x -f "$ROOT/.build/int8-custom/contract-1.elf" > "$ROOT/.build/int8-custom/contract-1-wsl.log" 2>&1
grep -q DOT4_CONTRACT_PASS "$ROOT/.build/int8-custom/contract-1-wsl.log"
make -B -C "$ROOT/verification/coremark" OUT="$ROOT/.build/int8-custom/coremark" ITERATIONS=1 RUN_TYPE=validation
ENABLE_WAVES=no ./build/test.x -f "$ROOT/.build/int8-custom/coremark/coremark.elf" > "$ROOT/.build/int8-custom/coremark-enabled-wsl.log" 2>&1
grep -Fq 'COREMARK_METRICS cycles=375356 retired=315450 cpi_x1000=1189' "$ROOT/.build/int8-custom/coremark-enabled-wsl.log"
! grep -Eq 'ERROR! (list|matrix|state) crc|TEST FAILED' "$ROOT/.build/int8-custom/coremark-enabled-wsl.log"
echo DOT4_ENABLED_ISA_COREMARK_PASS
