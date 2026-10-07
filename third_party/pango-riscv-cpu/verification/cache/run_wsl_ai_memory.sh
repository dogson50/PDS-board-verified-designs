#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
bash "$ROOT/verification/int8_custom/build.sh"
bash "$ROOT/verification/cache/run_wsl_cache_workloads.sh"
LOG="$ROOT/.build/cache-workloads/yolo-conv-tile.log"
cd "$ROOT/top_cache_axi/tb"
timeout 120s env ENABLE_WAVES=no SEED=1 CACHE_RAM_BYTES=65536 ./build/test.x \
    -f "$ROOT/.build/int8-custom/w3-b0.elf" > "$LOG" 2>&1
cat "$LOG"
grep -q CONTROLLED_PASS "$LOG"
! grep -Eq 'CONTROLLED_FAIL|TEST FAILED' "$LOG"
python3 "$ROOT/verification/cache/check_profile.py" "$LOG"
echo CACHE_YOLO_CONV_TILE_PASS
