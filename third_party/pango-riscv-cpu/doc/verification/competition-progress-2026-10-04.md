# Competition Progress: 2026-10-04

Start SHA: 6d6d8dfb11b38dc2df61c126110033232b95f74f.
Branch: perf/microarchitecture-profiling. Ending commit is the commit containing
this snapshot and the following Git review/commit records; no merge to main.

## Engineering Decision

READY_FOR_BOARD=YES for the defined local handoff gate and the stable TCM
competition top. CPU/system regression, benchmark/image paths, cache workload
evidence and an official-model reference milestone are available. Begin the
Pango board/PDS stage when external inputs are supplied. This is not a claim
that the full-feature cache/DDR/detection system or final submission is complete.

No performance RTL change is accepted. Predictor remains off in the performance
configuration. New RTL observability does not affect the issue decision or
cache datapath. The only correctness fix is a SystemC ELF loader boundary test:
an exclusive end of 0x10000 is allowed; oversize and wrapping ranges are rejected.

## Gates Actually Executed

| Gate | Result |
| --- | --- |
| WSL/SystemC/Verilator ISA matrix | TOTAL=71 PASS=65 FAIL=0 UNSUPPORTED=2 NOT_TESTED=4; rerun after loader fix |
| Windows/ModelSim ISA matrix | Same 71/65/0/2/4 |
| CoreMark TCM | CRC PASS, both environments; 375356 cycles, 315450 retired, truncated CPI x1000=1189 |
| Four INT8 kernels | Both environments PASS, AI_REPEAT=16; architectural counts unchanged |
| Synthetic AI graph | Both environments PASS; 220672 cycles, 198605 retired; class 1/checksum 133 |
| Competition UART/GPIO/timer top | Both environments PASS; cycles=1123, gpio_out=600d0001 |
| Cache basic + dirty eviction | PASS before and after instrumentation; directed I/D refill=12/8, writeback=2 |
| Cache CoreMark + AI graph | PASS, exact CRC/checksum and independent profile accounting |
| Official micro_speech | Host and both RTL environments PASS for three inputs; counters/output match |
| TCM load bounds | Valid upper boundary executes; oversize and uint32 wrap rejected |
| FPGA CoreMark image | Build PASS; profile_markers=0, performance seeds, UART output |

The 2 unsupported and 4 not-tested manifest entries are unchanged; they are
not transformed into PASS. Additional workload gates are outside the ISA count.
No complete ISA-compliance or all-privilege-mode claim is made.

## Evidence Relevant to Scoring

RV32I/M, multi-stage pipeline, data/control hazards, UART/GPIO, timer, exception
and machine interrupt behavior remain validated within the existing matrix.
Optional 16-entry BTB/BHT recovery remains functional; prior negative benchmark
performance keeps it disabled by default.

Cache now has first-lookup hit/miss accounting excluding replay, refill/writeback,
AXI command/beat and demand miss-service evidence. CoreMark hit rates are
I 99.9594% / D 99.9624%, AI graph I 99.9927% / D 99.8410%. In the fixed seed-1
low-latency BFM, CoreMark uses 379036 cycles and the graph 222184 cycles.
Independent I/D ports do not model DDR arbitration, refresh or board bandwidth.
ModelSim cache declaration compatibility remains explicitly incomplete.

Timed TCM CoreMark excess is explained by about 39046 redirects, 20832 load RAW
cycles and 6 CSR cycles, with a one-cycle sampling boundary. Fetch backpressure
overlaps dependency stalls. No demonstrated low-risk local optimization passes
the benefit/timing-risk gate. See [timed-bottlenecks.md](timed-bottlenecks.md).

Official micro_speech uses an 18800-byte FlatBuffer; generated target weights
are 16640 bytes plus 48 bias bytes. All graph operators execute using pinned
upstream kernels. Target code/read-only data=23732, tensor bytes=5968, reserved
stack=8192, gap to stack=19452. Ramp fixture: 8166130 cycles / 7200149 retired,
output [-128,-122,-116,110]. Preprocessing and accuracy remain separate untested
work. See [model evidence](../competition/ai-model-selection.md).

Final route: INT8 YOLOv3-tiny, 160/320 RGB. The real cfg gives a 160 planning
budget of 411609600 MAC, 8845488 INT8 weight bytes, 512000 materialized live
activation bytes before scratch/DMA. Layers 12 and 21 contribute 50.15% of
convolution MACs. Plan external memory and tiled conv reuse; current CPU-only
results do not establish real-time detection. Packed-dot is worth an experiment
but is not yet justified as an accepted ISA change. See
[application route](../competition/ai-application-route.md).

Largest remaining delivery gaps:

1. Pango timing/resources and formal runtime: BLOCKED_BY_PDS/BLOCKED_BY_BOARD.
2. Full cache/DDR/MMIO/DMA system integration and shared-memory behavior: PARTIAL.
3. Quantized detector export/calibration, golden detections and application IO:
   PARTIAL; physical IO additionally BLOCKED_BY_BOARD.

No Fmax, LUT/FF/BRAM/DSP, formal CoreMark/MHz/CoreMark/LUT, recognition accuracy,
FPS or FPGA acceleration result is fabricated from these simulations.

## Fixed Reproduction Flow

Run build scripts serially when they share top_tcm_axi/tb, cache build folders
or software output paths. Do not run two rebuilds of the same harness together.

WSL, repository root:

```bash
bash verification/riscv_tests/run_wsl_regression.sh
SYSTEMC_HOME=/usr bash verification/coremark/run_wsl_coremark.sh
bash verification/ai_microbench/run_wsl_ai_microbench.sh
bash verification/ai_model/run_wsl_operator_graph_smoke.sh
bash verification/competition/run_wsl_competition_smoke.sh
bash verification/cache/run_wsl_cache_workloads.sh
bash verification/ai_model/prepare_model_sources.sh
bash verification/ai_model/prepare_cpp_headers.sh
bash verification/ai_model/run_wsl_micro_speech.sh
bash verification/coremark/build_fpga_coremark.sh
```

Windows PowerShell, each with -NoProfile -ExecutionPolicy Bypass -File:

```text
verification/modelsim/run_riscv_regression.ps1 -MaxCycles 200000
verification/coremark/run_modelsim_coremark.ps1
verification/ai_microbench/run_modelsim_ai_microbench.ps1
verification/ai_model/run_modelsim_operator_graph_smoke.ps1
verification/modelsim/run_competition.ps1
verification/ai_model/run_modelsim_operator_graph_smoke.ps1 -Workload micro_speech -MaxCycles 60000000
```

Tools: Ubuntu-A WSL, GCC cross 13.2.0, SystemC 2.3.4, Verilator 5.020,
ModelSim SE-64 2020.4. New model dependency pins and archive digest live in the
model setup scripts/requirements file. Only 25 MiB of target C/C++ headers are
extracted from the xPack archive; no global toolchain is replaced. Sources,
models, generated arrays, binaries, waveforms and logs remain ignored.
