# Timed Workload Decisions, 2026-10-04

Historical profile at f9b5dd8 and earlier. Current optional DOT4 acceptance and
controlled measurements are recorded in [int8-custom-experiment.md](int8-custom-experiment.md).
The default CoreMark configuration and its redirect/load-RAW ranking remain unchanged.

Starting revision: `6d6d8df`. No CPU performance change is accepted in this round.
New observability partitions the existing scoreboard block signal; it never
participates in issue decisions. Both simulators reproduce the same 20,832
load-RAW cycles, with zero post-memory-unit, load-WAW, multiply or residual
scoreboard cycles.

## CoreMark

One iteration, 2K validation seeds, GCC 13.2.0, RV32IM/Zicsr/Zifencei, ILP32,
`-O2 -mno-relax`, direct redirect and MUL E1 bypass enabled, predictor disabled.
Architectural counters remain 375356 cycles / 315450 retired / CPI 1.189 with
markers. The unchanged marker-free baseline is 375330 / 315440.

| WSL iterate() diagnostic window | Count | Interpretation |
| --- | ---: | --- |
| cycles / retire | 375321 / 315436 | excess 59885 sampled cycles |
| redirect | 39046 | dominant control cost, about 65.2% of excess |
| scoreboard | 20832 | all load RAW, about 34.8% of excess |
| CSR block | 6 | marker boundary serialization |
| LSU/pipe/divider/unclassified block | 0 | no opportunity in this interval |
| fetch backpressure | 20838 | overlaps scoreboard + CSR; do not add again |

The three main event counts sum to 59884; the one-cycle residual is a sampling
boundary. ModelSim samples adjacent phases: redirect 39047, retire 315435,
CSR block 5. Architectural counters and load-RAW totals match exactly. Branch
request/taken signals are level samples (104009/78094), not unique retired
branch counts; 39046 redirects must not be added to fetch-drop/redirect again.

The reason priority is post-memory unit restriction, load RAW, load WAW,
multiply dependency, residual. It follows the actual operand/rd scoreboard
comparisons, including conservative x0/unused-operand behavior. With current
load E2 bypass enabled, all measured RAW blocks are against E1 loads.

Highest-value candidates are fewer control redirects and E1 load-use latency.
Neither has a demonstrated low-risk local fix: predictor-on was slower, while
earlier load delivery can add a RAM-to-operand/branch critical path or require
rescheduling. The theoretical total ceilings are 10.4% and 5.55% of current
cycles respectively; they are not projected achievable speedups. Keep predictor
off and direct the present effort to cache/system/AI. Do not rebuild the pipe
for a speculative sub-percent gain without PDS timing evidence.

## INT8 Decision

Same configuration, AI_REPEAT=16, both simulators pass:

| Kernel | MACs | Cycles | Retired | Issued loads/stores | Redirects | Cycles/MAC |
| --- | ---: | ---: | ---: | --- | ---: | ---: |
| dot | 1024 | 12368 | 11322 | 2048 / 1 | 1023 | 12.08 |
| GEMM | 8192 | 125841 | 117564 | 16448 / 1025 | 8254 | 15.36 |
| convolution | 9216 | 159922 | 150621 | 18496 / 1025 | 9278 | 17.35 |

TCM memory/scoreboard stalls are zero in these timed intervals. Scalar loop,
addressing and data movement instructions dominate dynamic instruction count;
the multiply count is only about 6-9% of retired instructions. A four-lane
dot instruction is worth a controlled packing/kernel experiment, but replacing
multiply alone cannot promise a 4x application speedup. Data packing costs,
non-contiguous depthwise access, quantization and loop changes must be included.

No custom ISA is added this round. A future acceptance comparison must cover
dot, convolution and the official model or detection kernels, with exact
outputs, cycles/retired, code/memory impact and eventual PDS timing/resources.
