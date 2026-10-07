#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CACHE_VERILATE_PARAMS='--trace -GENABLE_CUSTOM_DOT4=1 -GSUPPORT_MUL_E1_BYPASS=1' \
    bash "$ROOT/verification/cache/run_wsl_cache_smoke.sh"
LOG="$ROOT/.build/int8-custom/cache-dot4.log"
cd "$ROOT/top_cache_axi/tb"
timeout 120s env ENABLE_WAVES=no SEED=1 CACHE_RAM_BYTES=65536 ./build/test.x \
    -f "$ROOT/.build/int8-custom/w3-b2.elf" > "$LOG" 2>&1
cat "$LOG"
grep -q CONTROLLED_PASS "$LOG"
! grep -Eq 'CONTROLLED_FAIL|TEST FAILED' "$LOG"
python3 "$ROOT/verification/cache/check_profile.py" "$LOG"
echo DOT4_CACHE_HOLD_PASS
