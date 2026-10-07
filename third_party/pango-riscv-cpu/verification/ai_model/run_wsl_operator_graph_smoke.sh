#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$BASH_SOURCE")/../.." && pwd)"
OUT_DIR="${AI_MODEL_OUT:-$ROOT_DIR/.build/ai_model}"
MODEL_REPEAT="${MODEL_REPEAT:-1}"
TEST_TIMEOUT_SEC="${TEST_TIMEOUT_SEC:-120}"
SYSTEMC_HOME="${SYSTEMC_HOME:-/usr}"
VERILATOR_SRC="${VERILATOR_SRC:-/usr/share/verilator/include}"
LIB_OPT="${LIB_OPT:-/usr/lib/x86_64-linux-gnu/libsystemc.so}"
SUPPORT_MUL_E1_BYPASS="${SUPPORT_MUL_E1_BYPASS:-1}"

export PATH="${RISCV_TOOLCHAIN_BIN:-$HOME/.local/riscv-tools/usr/bin}:$PATH"

make -C "$ROOT_DIR/verification/ai_model" clean
make -C "$ROOT_DIR/verification/ai_model" OUT="$OUT_DIR" MODEL_REPEAT="$MODEL_REPEAT"
python3 "$ROOT_DIR/verification/ai_model/reference.py"

pushd "$ROOT_DIR/top_tcm_axi/tb" >/dev/null
env -u NAME -u SRC make -f makefile.generate_verilated CORE=riscv NAME=riscv_tcm_top SRC=riscv_tcm_top clean
env -u NAME -u SRC make -f makefile.generate_verilated CORE=riscv NAME=riscv_tcm_top SRC=riscv_tcm_top VERILATE_PARAMS="--trace -GSUPPORT_MUL_E1_BYPASS=$SUPPORT_MUL_E1_BYPASS"
env -u NAME -u SRC make -f makefile.build_verilated clean
env -u NAME -u SRC make -f makefile.build_verilated -j2 SYSTEMC_HOME="$SYSTEMC_HOME" VERILATOR_SRC="$VERILATOR_SRC" LIB_OPT="$LIB_OPT"
env -u NAME -u SRC make -f makefile.build_sysc_tb clean
env -u NAME -u SRC make -f makefile.build_sysc_tb -j2 SYSTEMC_HOME="$SYSTEMC_HOME" VERILATOR_SRC="$VERILATOR_SRC"

set +e
output=$(timeout --foreground "${TEST_TIMEOUT_SEC}s" env -u NAME ENABLE_WAVES=no ./build/test.x -f "$OUT_DIR/operator_graph_smoke.elf" 2>&1)
status=$?
set -e
popd >/dev/null

printf "%s\n" "$output"
if [[ $status -ne 0 || "$output" != *"AI_OPERATOR_GRAPH_PASS"* ||
      "$output" != *"AI_OPERATOR_GRAPH_METRICS"* ||
      "$output" != *"WSL_WORKLOAD_PROFILE cycles="* ||
      "$output" == *"WSL_WORKLOAD_PROFILE_MISSING"* ||
      "$output" == *"TEST FAILED"* ]]; then
    echo "WSL_AI_OPERATOR_GRAPH_FAIL status=$status" >&2
    exit 1
fi
echo "WSL_AI_OPERATOR_GRAPH_PASS MODEL_REPEAT=$MODEL_REPEAT"
