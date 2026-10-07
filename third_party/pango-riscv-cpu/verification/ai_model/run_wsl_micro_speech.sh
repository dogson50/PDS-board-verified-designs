#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
bash "$ROOT/verification/ai_model/build_micro_speech.sh"
# Build the exact standard performance configuration and retain its basic gate.
bash "$ROOT/verification/wsl_baseline.sh"
cd "$ROOT/top_tcm_axi/tb"
timeout --foreground 300s env ENABLE_WAVES=no ./build/test.x \
    -f "$ROOT/.build/micro-speech/micro_speech.elf" > "$ROOT/.build/micro-speech/wsl.log" 2>&1
cat "$ROOT/.build/micro-speech/wsl.log"
grep -q 'MICRO_SPEECH_INFERENCE_PASS fixtures=3' "$ROOT/.build/micro-speech/wsl.log"
[[ "$(grep -c '^MICRO_SPEECH_METRICS fixture=' "$ROOT/.build/micro-speech/wsl.log")" == 3 ]]
! grep -Eq 'MICRO_SPEECH_FAIL|TEST FAILED|PROFILE_MISSING' "$ROOT/.build/micro-speech/wsl.log"
bash "$ROOT/verification/ai_model/check_tcm_load_bounds.sh"
echo MICRO_SPEECH_WSL_PASS
