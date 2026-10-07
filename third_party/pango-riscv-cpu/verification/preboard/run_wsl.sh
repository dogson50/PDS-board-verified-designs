#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/.build/preboard-wsl"
mkdir -p "$OUT"
export PATH="${RISCV_TOOLCHAIN_BIN:-$HOME/.local/riscv-tools/usr/bin}:$PATH"
# Fix the performance configuration even when the caller used an experiment.
export VERILATE_PARAMS='--trace'
export SUPPORT_MUL_E1_BYPASS=1 ENABLE_BRANCH_PREDICTOR=0 ENABLE_BRANCH_PREDICTOR_REDIRECT=0
git -C "$ROOT" rev-parse HEAD > "$OUT/commit.txt"
git -C "$ROOT" status --porcelain > "$OUT/worktree.txt"
bash "$ROOT/verification/riscv_tests/run_wsl_regression.sh" > "$OUT/isa.log" 2>&1
grep 'REGRESSION_SUMMARY' "$OUT/isa.log"
python3 "$ROOT/verification/preboard/check_log.py" isa "$OUT/isa.log"

run_image() {
    local kind="$1" image="$2"
    (cd "$ROOT/top_tcm_axi/tb" && timeout 300s env ENABLE_WAVES=no ./build/test.x -f "$image") > "$OUT/$kind.log" 2>&1
    python3 "$ROOT/verification/preboard/check_log.py" "$kind" "$OUT/$kind.log"
}
for markers in 0 1; do
    name=coremark
    [[ "$markers" == 0 ]] && name=coremark-free
    make -B -C "$ROOT/verification/coremark" OUT="$OUT/$name" ITERATIONS=1 RUN_TYPE=validation PROFILE_MARKERS="$markers" > "$OUT/$name-build.log" 2>&1
    run_image "$name" "$OUT/$name/coremark.elf"
done
make -B -C "$ROOT/verification/coremark" OUT="$OUT/coremark-long" ITERATIONS=16 RUN_TYPE=validation > "$OUT/coremark-long-build.log" 2>&1
run_image coremark-long "$OUT/coremark-long/coremark.elf"
make -B -C "$ROOT/verification/ai_microbench" AI_REPEAT=16 > "$OUT/kernels-build.log" 2>&1
for kernel in dot_i8 gemm_i8 conv_i8 relu_i8; do run_image "$kernel" "$ROOT/.build/ai_microbench/$kernel.elf"; done
make -B -C "$ROOT/verification/ai_model" MODEL_REPEAT=1 > "$OUT/graph-build.log" 2>&1
run_image graph "$ROOT/.build/ai_model/operator_graph_smoke.elf"
make -B -C "$ROOT/verification/ai_model" OUT="$OUT/graph-long" MODEL_REPEAT=32 > "$OUT/graph-long-build.log" 2>&1
run_image graph-long "$OUT/graph-long/operator_graph_smoke.elf"
bash "$ROOT/verification/ai_model/build_micro_speech.sh" > "$OUT/model-build.log" 2>&1
run_image micro-speech "$ROOT/.build/micro-speech/micro_speech.elf"
bash "$ROOT/verification/int8_custom/build.sh" > "$OUT/dot4-build.log" 2>&1
run_image dot4-off "$ROOT/.build/int8-custom/contract-0.elf"
bash "$ROOT/verification/ai_model/check_tcm_load_bounds.sh" > "$OUT/bounds.log" 2>&1
bash "$ROOT/verification/competition/run_wsl_competition_smoke.sh" > "$OUT/competition.log" 2>&1
grep COMPETITION_WSL_VERILATOR_PASS "$OUT/competition.log"
bash "$ROOT/verification/cache/run_wsl_ai_memory.sh" > "$OUT/cache.log" 2>&1
grep -E 'CACHE_(WORKLOAD_PASS name|YOLO_CONV_TILE_PASS)' "$OUT/cache.log"
bash "$ROOT/verification/coremark/build_fpga_coremark.sh" > "$OUT/fpga-image.log" 2>&1
echo PREBOARD_WSL_PASS
