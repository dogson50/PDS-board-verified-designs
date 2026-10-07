#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/.build/micro-speech"
TFLM="$ROOT/.build/tflite-micro"
GEMM="$ROOT/.build/gemmlowp"
MODEL="$TFLM/tensorflow/lite/micro/examples/micro_speech/models/micro_speech_quantized.tflite"
export PATH="${RISCV_TOOLCHAIN_BIN:-$HOME/.local/riscv-tools/usr/bin}:$PATH"
export PYTHONPATH="$ROOT/.build/model-python${PYTHONPATH:+:$PYTHONPATH}"
[[ "$(git -C "$TFLM" rev-parse HEAD)" == 3f787dcff5c4693f3436a65aff1b268538a07bdb ]]
[[ "$(git -C "$GEMM" rev-parse HEAD)" == 719139ce755a0f31cbf1c37f7f98adcc7fc9f425 ]]
mkdir -p "$OUT"
python3 "$ROOT/verification/ai_model/export_micro_speech.py" --model "$MODEL" --output "$OUT/micro_speech_data.h"
common=( -std=c++17 -O2 -DNDEBUG -DTFLITE_SINGLE_ROUNDING=0 -I"$TFLM" -I"$GEMM" -I"$OUT" )
source=( "$ROOT/verification/ai_model/micro_speech_inference.cc" "$TFLM/tensorflow/lite/micro/kernels/internal/common.cc" )
g++ "${common[@]}" -DMICRO_SPEECH_HOST "${source[@]}" -o "$OUT/host-reference"
"$OUT/host-reference" | tee "$OUT/host.log"
headers="$ROOT/.build/cpp-headers/include"
[[ -f "$headers/c++/13.2.0/riscv-none-elf/rv32im/ilp32/bits/c++config.h" ]] || {
    echo 'Run verification/ai_model/prepare_cpp_headers.sh first' >&2; exit 2;
}
riscv64-unknown-elf-g++ "${common[@]}" -march=rv32im_zicsr_zifencei -mabi=ilp32 \
    -DTF_LITE_USE_GLOBAL_CMATH_FUNCTIONS \
    -isystem "$headers/c++/13.2.0" \
    -isystem "$headers/c++/13.2.0/riscv-none-elf/rv32im/ilp32" -isystem "$headers" \
    -mcmodel=medany -mno-relax -fno-builtin -fno-exceptions -fno-rtti \
    -fno-threadsafe-statics -ffunction-sections -fdata-sections -nostdlib -nostartfiles \
    -Wl,--gc-sections,--no-relax,--build-id=none,-Map="$OUT/micro_speech.map" \
    -T"$ROOT/verification/ai_model/link_micro_speech.ld" \
    "$ROOT/verification/coremark/start.S" "${source[@]}" -lgcc -o "$OUT/micro_speech.elf"
riscv64-unknown-elf-size "$OUT/micro_speech.elf"
riscv64-unknown-elf-objdump -d "$OUT/micro_speech.elf" > "$OUT/micro_speech.dump"
