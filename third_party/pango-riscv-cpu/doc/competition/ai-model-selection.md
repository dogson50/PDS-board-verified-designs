# Official micro_speech Runtime Milestone

Status, 2026-10-04: complete feature-tensor inference passes host, WSL
SystemC/Verilator and Windows ModelSim. This is an intermediate runtime
milestone. The final competition route is lightweight object detection;
see [ai-application-route.md](ai-application-route.md).

## Provenance

- Source: https://github.com/tensorflow/tflite-micro
- Revision: 3f787dcff5c4693f3436a65aff1b268538a07bdb.
- Model: tensorflow/lite/micro/examples/micro_speech/models/micro_speech_quantized.tflite.
- TFLM/model: Apache-2.0. Gemmlowp: Apache-2.0,
  revision 719139ce755a0f31cbf1c37f7f98adcc7fc9f425.
- Model: **18800 bytes**, SHA256
  09e5e2a9dfb2d8ed78802bf18ce297bff54281a66ca18e0c23d69ca14f822a83.
- Sources, original notices and model are fetched into ignored .build/.
  Generated arrays, ELF, maps and dependency archives are not committed.

Exact shapes, per-channel scales and reference tensor hashes are recorded in
[the model manifest](../verification/micro-speech-reference.json).

| Item | Extracted value |
| --- | --- |
| Input | INT8 [1,1960], viewed as [1,49,40,1]; scale 0.10171568393707275, zero point -128 |
| Operators | Reshape v1, DepthwiseConv2D v3 + ReLU, FullyConnected v4, Softmax v2 |
| Depthwise weights | INT8 [1,10,8,8], 640 bytes; per-channel scales, zero points 0 |
| Depthwise configuration | SAME, stride 2x2, depth multiplier 8; output [1,25,20,8] |
| Activation | 4000 bytes; scale 0.08418698608875275, zero point -128 |
| FC weights | INT8 [4,4000], 16000 bytes; scale 0.0004787050711456686, zero point 0 |
| Biases | 8+4 INT32 values, 48 bytes |
| Logits | INT8 [1,4]; scale 0.09173192083835602, zero point 14 |
| Output | INT8 [1,4]; scale 1/256, zero point -128; silence/unknown/yes/no |
| Nominal MACs | 320000 depthwise + 16000 FC, before padding skips |
| Unsupported model operators | None in the fixed scheduled graph |

## Runtime and Memory

The exporter checks the model hash/options and reads actual weights, biases
and scales. The target calls the pinned upstream reference depthwise, FC and
integer softmax kernels; reshape aliases the feature buffer. This is a fixed
scheduled graph, not a general FlatBuffer interpreter/TFLM allocator port.

LiteRT 1.2.0 BUILTIN_REF, one host thread, supplies independent expected data.
The same C++ kernels first pass on host. The RV32IM image checks all 4000
depthwise bytes by FNV-1a, all four logits exactly and all four output bytes
exactly. SHA256 intermediate hashes are also retained in the manifest.
These three synthetic feature tensors validate the official trained graph's
arithmetic/runtime, not spoken-word accuracy.

| TCM allocation, GCC 13.2.0 -O2 | Bytes |
| --- | ---: |
| Instructions .text | 6512 |
| Read-only weights, quantization, fixtures and strings | 17220 |
| Static feature/activation/logits/output buffers | 5968 |
| Reserved stack [0xe000,0x10000) | 8192 |
| Total occupied/reserved | 37892 |
| Gap from _end=0x9404 to stack | 19452 |

Entry is 0x2000; the 8192 bytes below entry are separately unused. The full
FlatBuffer is not duplicated in target RAM. The linker rejects stack overlap.
8 KiB is a reserve, not a measured stack high-water mark. The upstream example's
**28584-byte arena** is explicitly an Xtensa-P6-based estimate covering the
larger of preprocessor/model usage. It is not an RV32 arena measurement. This
fixed runtime has 5968 static tensor bytes and no allocator, with no TCM gap.

## Actual Dual-Environment Result

Predictor off, MUL E1 bypass on. Both simulators agree exactly:

| Feature input | Cycles | Retired | Output INT8 |
| --- | ---: | ---: | --- |
| All zero point (-128) | 8155386 | 7189375 | -64,-64,-64,-64 |
| All integer zero | 8164533 | 7198697 | -128,-121,-120,113 |
| ((i*37+11)%256)-128 | 8166130 | 7200149 | -128,-122,-116,110 |

Required markers: MICRO_SPEECH_INFERENCE_PASS fixtures=3 and
MICRO_SPEECH_DUAL_ENVIRONMENT_PASS fixtures=3.

The last fixture has 575528 scoreboard cycles: 285761 post-memory restrictions,
285767 load RAW and 4000 load WAW. Profile: 1362431 loads, 95170 stores, 596294
multiply samples and 390440 redirects; LSU/pipe stalls are zero. Multiply
samples include address/quantization arithmetic, so they are not MAC counts.
This workload differs materially from the synthetic graph; packed-dot must be
evaluated with its actual schedule and packing costs.

The separate audio preprocessor has 18 registered operators and is not ported.
PCM/microphone IO, end-to-end speech recognition and recognition accuracy are
unvalidated. micro_speech is not the final competition application.

## Reproduce

WSL, repository root:

~~~bash
bash verification/ai_model/prepare_model_sources.sh
bash verification/ai_model/prepare_cpp_headers.sh
bash verification/ai_model/run_wsl_micro_speech.sh
~~~

Windows:

~~~powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File verification/ai_model/run_modelsim_operator_graph_smoke.ps1 -Workload micro_speech -MaxCycles 60000000
~~~

Compare archived UTF-8/PowerShell UTF-16 logs:

~~~bash
python3 verification/ai_model/check_micro_speech.py <wsl.log> <modelsim.log>
PYTHONPATH=.build/model-python python3 verification/ai_model/inspect_micro_speech.py \
  --model .build/tflite-micro/tensorflow/lite/micro/examples/micro_speech/models/micro_speech_quantized.tflite \
  --expected doc/verification/micro-speech-reference.json \
  --output .build/micro-speech-reference.json
~~~

Dependencies are isolated: Python 3.12, numpy 2.2.6, flatbuffers 25.12.19,
tflite schema 2.18.0 and ai-edge-litert 1.2.0. The Ubuntu GCC package contains
C++ compiler binaries but no newlib/libstdc++ headers. Header setup downloads
the checksum-pinned xPack 13.2.0-2 archive (514514778 bytes), extracts only about
25 MiB of target headers into .build/cpp-headers, and changes no global packages.
The RV32IM/ILP32-specific C++ configuration and TFLM's supported
TF_LITE_USE_GLOBAL_CMATH_FUNCTIONS option are used. The distribution retains
newlib notices and GCC's runtime-library exception.

Compilation uses -nostdlib, -fno-builtin, -fno-exceptions, -fno-rtti and section
GC. Only required kernels, local byte memory helpers and libgcc are linked.
No hosted C++ runtime or floating-point ISA is needed. GCC 13's hosted-header
mode is needed to parse upstream's unused cmath templates; -ffreestanding
rejects those headers and is not used for this target.

A pre-existing harness bug rejected ELF regions ending exactly at 0x10000.
The loader now uses an overflow-safe half-open bound. check_tcm_load_bounds.sh
rejects a stack ending 32 bytes beyond TCM and a wrapping 32-bit range. This
is a verification fix, not a CPU RTL bug.
