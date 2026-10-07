# AI Model Verification

The original synthetic graph below remains a separate regression. Official
micro_speech now also passes the complete feature-tensor graph on host and both
RTL environments. Run `prepare_model_sources.sh`, `prepare_cpp_headers.sh`,
then `run_wsl_micro_speech.sh`. Windows uses
`run_modelsim_operator_graph_smoke.ps1 -Workload micro_speech -MaxCycles 60000000`.
The shared runner retains the explicit CSR pass protocol for both workloads.

Pinned sources, isolated dependencies, fixture outputs, memory use and remaining
audio/accuracy limits are recorded in `doc/competition/ai-model-selection.md`.
The final YOLO route is in `doc/competition/ai-application-route.md`;
`analyze_yolo.py` produces the reproducible static architecture budget.

## Original Operator Graph Smoke

The original program is a bare-metal bring-up for the micro_speech route.
It is intentionally named operator_graph_smoke: it is not the official
TensorFlow Lite Micro model, does not contain official model weights, and does
not claim end-to-end speech accuracy.

The program uses the same input shape and representative INT8 path as the
candidate model route:

  49x40 int8 feature input
    -> 3x3 stride-2 int8 convolution
    -> int8 ReLU/clamp
    -> global average pooling
    -> int8 fully-connected logits
    -> argmax

The independent host reference is reference.py. The expected result is class
1, checksum 133. The workload emits AI_OPERATOR_GRAPH_PASS and the existing
TCM testbench must also report a workload-bounded profile.

## WSL/SystemC/Verilator

Run: bash verification/ai_model/run_wsl_operator_graph_smoke.sh

## Windows/ModelSim

Run: powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\verification\ai_model\run_modelsim_operator_graph_smoke.ps1

MODEL_REPEAT defaults to 1. Increase it only when a longer profiling interval
is needed; the smoke remains a correctness check, not a benchmark score.
