# AI Operator Graph Smoke Evidence

Recorded: 2026-10-03
Reverified: 2026-10-04

## Purpose

This test is the first bare-metal AI application-shaped workload in the
repository. It verifies that a representative INT8 operator graph can be
compiled for the RV32IM TCM target, loaded through the existing image path,
executed by the CPU, and checked against an independent host reference in both
RTL simulation environments.

It is deliberately a smoke test, not a claim that the official TensorFlow
Lite Micro `micro_speech` model has been deployed. The program uses synthetic
input and weights and does not measure speech-recognition accuracy.

## Graph and reference

```text
49x40 INT8 feature input
    -> 3x3 stride-2 INT8 convolution
    -> INT8 ReLU/clamp
    -> global average pooling
    -> INT8 fully connected logits
    -> argmax
```

The workload is implemented in
`verification/ai_model/operator_graph_smoke.c`. The scalar host reference is
`verification/ai_model/reference.py`; it must agree before the RTL run is
accepted. The fixed expected values are:

```text
pooled=[24,19,18,14]
logits=[-86,88,48,82]
```

The class is `1` and the checksum is `133`. These values are the stable
functional gate and are retained here to make accidental reference changes
visible.

## Pass protocol

The program emits human-readable output through the existing `dscratch` test
protocol and writes a dedicated simulation pass command `0x04000000` after the
functional result. ModelSim is invoked with `+OPERATOR_GRAPH_MODE=1`. In that
mode the TCM regression testbench does not treat the ordinary text characters
`P` and `F` as the test result, because the string `AI_OPERATOR_GRAPH_PASS`
contains a `P`. It accepts the dedicated command only after the workload has
reported its result and the normal exit marker is observed.

The workload profile markers are `0x02000000` and `0x03000000`. They bound the
operator graph rather than boot, text output, or shutdown. Architectural
`mcycle` and `minstret` printed by the program remain the comparison authority;
the simulator-side profile is diagnostic and is allowed to differ by a small
sampling phase at the marker instruction.

## Reproduction

WSL/SystemC/Verilator:

```powershell
wsl.exe -d Ubuntu-A -- env -i `
  HOME=/home/shixin `
  PATH=/home/shixin/.local/riscv-tools/usr/bin:/usr/bin:/bin `
  TEST_TIMEOUT_SEC=120 `
  bash -lc 'cd /mnt/a/ultraembedded-riscv; bash verification/ai_model/run_wsl_operator_graph_smoke.sh'
```

Windows/ModelSim SE-64 2020.4:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File .\verification\ai_model\run_modelsim_operator_graph_smoke.ps1
```

`MODEL_REPEAT` defaults to `1`. Repeating the graph is useful for stress or
longer simulator runs, but the default smoke result is the fixed correctness
gate and is not a benchmark score.

## Observed result

Both environments produced:

```text
AI_OPERATOR_GRAPH_METRICS model=micro_speech_graph_smoke cycles=220672 retired=198605 cpi_x1000=1111 class=1 checksum=133
AI_OPERATOR_GRAPH_PASS
```

The workload-bounded simulator profile was:

```text
WSL_WORKLOAD_PROFILE cycles=220652 ...
MODELSIM_WORKLOAD_PROFILE cycles=220652 ...
```

The 20-cycle difference from the architectural interval is the expected
marker/measurement boundary: the program's `mcycle` reads include the marker
instructions at the edges, while the simulator profile excludes the marker
cycles themselves. Issue and retire event totals can differ by one between WSL
and ModelSim because the two harnesses sample the same RTL event on adjacent
simulation phases. This does not change the architectural result.

The final simulator markers were:

```text
WSL_AI_OPERATOR_GRAPH_PASS MODEL_REPEAT=1
MODELSIM_AI_OPERATOR_GRAPH_PASS MODEL_REPEAT=1
```

## What this proves

- The RV32IM bare-metal compiler and linker path can build an AI-shaped image.
- The existing TCM image loaders work for the new workload.
- INT8 convolution, activation, pooling, fully connected arithmetic and
  result reporting execute correctly on the current CPU.
- WSL/SystemC/Verilator and Windows/ModelSim agree on the architectural result.
- The workload can be profiled without counting the entire simulation harness.

## What this does not prove

- It is not the official `micro_speech` model.
- It does not contain official model weights or quantization parameters.
- It does not establish tensor-arena size, TCM fit, audio preprocessing,
  recognition accuracy, board latency, FPS, or CoreMark-equivalent scoring.
- It does not justify a custom INT8 instruction or accelerator by itself.

The next model milestone is to import the official quantized model with its
license, extract exact tensor and operator metadata, produce a host-side
reference output, and then measure whether the current TCM and operator set can
carry the complete path.
