#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/.build/micro-speech"
export PATH="${RISCV_TOOLCHAIN_BIN:-$HOME/.local/riscv-tools/usr/bin}:$PATH"
# The real model's .stack occupies [0xe000,0x10000) and must execute normally.
# The same segment one cache line higher, or wrapping uint32, must be rejected.
ulimit -c 0
for address in 0xe020 0xffffe000; do
    riscv64-unknown-elf-objcopy --change-section-address ".stack=$address" \
        "$OUT/micro_speech.elf" "$OUT/out-of-range.elf"
    set +e
    (cd "$ROOT/top_tcm_axi/tb" && timeout 10s env ENABLE_WAVES=no ./build/test.x \
        -f "$OUT/out-of-range.elf") > "$OUT/load-bounds-$address.log" 2>&1
    status=$?
    set -e
    [[ $status -ne 0 && $status -ne 124 ]]
    grep -q 'assertion failed: base <= 64' "$OUT/load-bounds-$address.log"
    ! grep -q MICRO_SPEECH_INFERENCE_PASS "$OUT/load-bounds-$address.log"
done
echo TCM_LOAD_BOUNDS_PASS
