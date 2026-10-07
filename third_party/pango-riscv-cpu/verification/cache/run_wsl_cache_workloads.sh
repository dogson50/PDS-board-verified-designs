#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT_DIR/.build/cache-workloads"
export PATH="${RISCV_TOOLCHAIN_BIN:-$HOME/.local/riscv-tools/usr/bin}:$PATH"
mkdir -p "$OUT"

# Rebuild and retain the basic/dirty-eviction gates in the same configuration.
CACHE_VERILATE_PARAMS="--trace -GSUPPORT_MUL_E1_BYPASS=1" \
    bash "$ROOT_DIR/verification/cache/run_wsl_cache_smoke.sh" > "$OUT/directed.log" 2>&1
grep -E '^CACHE_(WSL|METRICS|PROFILE)' "$OUT/directed.log"
make -B -C "$ROOT_DIR/verification/coremark" OUT="$OUT/coremark" ITERATIONS=1 RUN_TYPE=validation
make -B -C "$ROOT_DIR/verification/ai_model" OUT="$OUT/ai" MODEL_REPEAT=1

cd "$ROOT_DIR/top_cache_axi/tb"
for workload in coremark ai; do
    image="$OUT/coremark/coremark.elf"
    [[ "$workload" == ai ]] && image="$OUT/ai/operator_graph_smoke.elf"
    timeout --foreground 120s env ENABLE_WAVES=no SEED=1 CACHE_RAM_BYTES=65536 \
        ./build/test.x -f "$image" > "$OUT/$workload.log" 2>&1
    cat "$OUT/$workload.log"
    if grep -Eq 'TEST FAILED|ERROR! (list|matrix|state) crc|PORT_TYPE_ERROR' "$OUT/$workload.log"; then
        exit 1
    fi
    if [[ "$workload" == coremark ]]; then
        for marker in 'seedcrc          : 0x18f2' '[0]crclist       : 0xe3c1' \
            '[0]crcmatrix     : 0x0747' '[0]crcstate      : 0x8d84' \
            '[0]crcfinal      : 0xe3c1' COREMARK_METRICS; do
            grep -Fq "$marker" "$OUT/$workload.log"
        done
    else
        grep -q AI_OPERATOR_GRAPH_PASS "$OUT/$workload.log"
    fi
    python3 "$ROOT_DIR/verification/cache/check_profile.py" "$OUT/$workload.log"
    echo "CACHE_WORKLOAD_PASS name=$workload seed=1 ram_bytes=65536 mul_e1_bypass=1"
done
