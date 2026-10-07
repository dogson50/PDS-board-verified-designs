#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
bash "$ROOT/verification/int8_custom/build.sh"
if [[ "${SKIP_RTL_BUILD:-0}" != 1 ]]; then
    VERILATE_PARAMS='--trace -GENABLE_CUSTOM_DOT4=1' bash "$ROOT/verification/wsl_baseline.sh"
fi
cd "$ROOT/top_tcm_axi/tb"
for image in "$ROOT"/.build/int8-custom/w*-b*.elf; do
    log="${image%.elf}-wsl.log"
    timeout 120s env ENABLE_WAVES=no ./build/test.x -f "$image" > "$log" 2>&1
    grep -q CONTROLLED_PASS "$log"
    ! grep -Eq 'CONTROLLED_FAIL|TEST FAILED' "$log"
    grep -E 'DOT4_METRICS|WSL_WORKLOAD_PROFILE cycles' "$log"
done
echo DOT4_WSL_EXPERIMENT_PASS
