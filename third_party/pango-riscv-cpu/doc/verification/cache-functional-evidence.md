# Cache Functional Evidence

Date: 2026-10-04

## Scope

This document records functional evidence for the existing `top_cache_axi`
cache path. It does not claim a cache RTL redesign, target-board timing,
resource utilization, or ModelSim cache functional execution. The pre-board workload
extension below adds simulation-only first-lookup hit/miss accounting.

The test uses the existing `riscv_core` plus the upstream `icache` and `dcache`
modules. Only the SystemC/Verilator verification harness and a standalone
software workload were extended.

## Reproduction

From WSL Ubuntu-A:

```bash
cd /mnt/a/ultraembedded-riscv
TEST_TIMEOUT_SEC=120 bash verification/cache/run_wsl_cache_smoke.sh
SEED=7 TEST_TIMEOUT_SEC=120 bash verification/cache/run_wsl_cache_smoke.sh
```

The script performs these steps:

1. Builds `verification/cache/cache_workload.elf` with
   `-march=rv32im_zicsr_zifencei -mabi=ilp32 -O2`.
2. Generates and builds the cache Verilator/SystemC testbench.
3. Runs `isa_sim/images/basic.elf` and checks all ten original output lines.
4. Runs the directed cache workload and checks its explicit pass marker.
5. Checks lower bounds on observed AXI transactions.

## Workload Contract

`verification/cache/cache_workload.c` places four words at:

| Symbol | Address | Purpose |
| --- | ---: | --- |
| `cache_a` | `0x00010000` | first dirty line |
| `cache_b` | `0x00012000` | second dirty line |
| `cache_c` | `0x00014000` | conflict line |
| `cache_d` | `0x00016000` | second conflict line |

For the current 32-byte line and 256-set geometry, these addresses share the
same set index bits `[12:5]` and differ in tag bits. The sequence performs:

- first load and repeated load of A;
- store and read-after-write of A;
- first load, store, and read-after-write of B;
- loads of C and D to force two-way conflict replacement;
- reloads of A and B to check writeback/refill data preservation.

The linker explicitly provides a 4 KiB stack region at `0x5000-0x5fff`. This
is required because the ELF loader creates memory regions from the image and
the workload uses normal C calls and stack frames.

## Observed AXI Evidence

The BFM now reports handshake-level counters at test termination:

- read burst commands and read beats;
- 8-beat line refill bursts and their beats;
- write burst commands and write beats;
- 8-beat line writeback bursts.

These are external AXI observations. They are not architectural hit/miss
counters and must not be presented as exact cache access statistics.

Representative directed result, reproduced with `SEED=1` and `SEED=7`:

```text
CACHE_WORKLOAD_PASS
CACHE_METRICS cycles=949..1000 icache_read_bursts=12 icache_line_refills=12 icache_read_beats=96 dcache_read_bursts=8 dcache_line_refills=8 dcache_read_beats=64 dcache_write_bursts=2 dcache_line_writebacks=2 dcache_write_beats=16
CACHE_WSL_DIRECTED_PASS
```

The exact cycle count varies with the BFM delay seed. The structural lower
bounds required by the regression are:

```text
icache_line_refills >= 1
dcache_line_refills >= 1
dcache_line_writebacks >= 2
dcache_write_beats >= 16
```

The basic ELF remains covered by the same script. A representative result is:

```text
CACHE_WSL_PASS tests=10
CACHE_METRICS cycles=14442 icache_line_refills=90 dcache_line_refills=147 dcache_line_writebacks=1
```

## Status and Limitations

- WSL/SystemC/Verilator basic cache smoke: PASS.
- WSL/SystemC/Verilator directed dirty eviction/writeback workload: PASS for
  seed 1 and seed 7.
- Functional evidence covers instruction refill, repeated instruction fetch,
  data refill, store, read-after-write, dirty eviction, writeback, refill, and
  AXI burst lengths as observed by the BFM.
- ICache/DCache first-lookup hit and miss totals are now instrumented for
  Verilator only; synthesized cache behavior is unchanged.
- ModelSim 2020.4 compile and elaboration now pass. Six cross-block declarations
  in DCache and one ICache declaration were moved before procedural use, and
  the D AXI ID connection now explicitly selects its four low bits. No state
  machine or cache policy changed. A pure HDL Cache functional suite remains open.
- FPGA timing, resources, DDR miss penalty, and board behavior remain unmeasured.

Therefore the readiness matrix should keep ICache, DCache, and AXI burst rows
at `PARTIAL`: functional WSL evidence is now real, but cross-tool and hardware
proof is still incomplete.

## CoreMark and AI Workload Profile (2026-10-04)

Run `bash verification/cache/run_wsl_cache_workloads.sh` in WSL. This rebuilds
the cache top with MUL E1 bypass enabled and predictor disabled, runs the basic
and directed gates, then runs the existing CoreMark validation ELF and AI graph.
Both pass, including CoreMark CRCs and the AI reference checksum. Seed is fixed
at 1; backing RAM is 64 KiB. Generated output is in `.build/cache-workloads/`.
The original smoke also passed before instrumentation (949-cycle directed run).

| Marker-bounded workload/cache | Access | Hit | Miss/refill | Hit rate | Writeback bursts | Read/write beats | Miss-service cycles |
| --- | ---: | ---: | ---: | ---: | ---: | --- | ---: |
| CoreMark I | 354483 | 354339 | 144 | 99.9594% | 0 | 1152 / 0 | 2814 |
| CoreMark D | 69162 | 69145 | 17 | 99.9754% | 0 | 136 / 0 | 338 |
| AI graph I | 220506 | 220490 | 16 | 99.9927% | 0 | 128 / 0 | 311 |
| AI graph D | 38357 | 38295 | 62 | 99.8384% | 2 | 496 / 16 | 1292 |
| YOLO conv tile I | 148104 | 148093 | 11 | 99.9926% | 0 | 88 / 0 | 198 |
| YOLO conv tile D | 36908 | 36351 | 557 | 98.4908% | 105 | 4456 / 840 | 14822 |

Each refill/writeback is an observed 8-beat AXI burst. Whole-run accounting
checks independently require access=hit+miss, miss=refill=read-bursts,
read-beats=8*read-bursts, writeback=write-bursts and write-beats=8*write-bursts.
`check_profile.py` fails the run on any discrepancy. The directed run still
observes I 12 refills, D 8 refills and 2 writebacks (16 write beats).

| Architectural interval | Cycles | Retired | CPI x1000 |
| --- | ---: | ---: | ---: |
| CoreMark cache | 378719 | 315450 | 1200 |
| CoreMark TCM, same marker-enabled software | 375356 | 315450 | 1189 |
| AI graph cache | 222269 | 198605 | 1119 |
| AI graph TCM | 220672 | 198605 | 1111 |

CoreMark cache adds 0.90% cycles and the graph adds 0.72% in this BFM. These
small working sets and low random BFM delays do not establish DDR performance.
CoreMark's printed port memory label is still `TCM`; the harness/configuration
above determines its actual cache path. It is not an official CoreMark score.

Definitions and boundaries:

- Access/hit/miss count the **first resolved lookup** of a CPU request.
  A simulation-only pending-miss flag excludes post-refill replay from hits.
  DCache maintenance requests and the uncached bypass are excluded.
- I accesses include speculative/wrong-path fetches, not retired instructions.
- `miss_service` counts detection through the cycle before the response;
  eviction waiting is included for a demand D miss. Maintenance-only writeback
  is counted in writebacks but excluded from demand miss-service cycles.
- `request_blocked` is request-valid without accept. It can be zero during a
  miss because the frontend is waiting for the accepted request's response.
- Marker-bounded counts exclude the marker sample itself. Raw sampled windows
  are 378653 / 222226 cycles; architectural intervals also include counter/marker
  overhead. Do not substitute one for the other.
- I/D miss service, request blocking and core stalls can overlap. They are
  diagnostics, not additive CPI components. Window-boundary transactions can
  straddle markers; full-run burst/beat conservation is checked separately.
- I/D BFM ports share backing bytes but have independent timing and no DDR
  controller arbitration or refresh. No DMA/cache-coherence claim is made.

The loader can now explicitly reserve `CACHE_RAM_BYTES=65536`, covering the
CoreMark stack not represented by its old ELF sections. Covered sections are
not allocated twice or re-zeroed; first-lookup statistics do not alter RTL ports.

## Pre-board AI Memory Evidence

`bash verification/cache/run_wsl_ai_memory.sh` adds one workload: the pure RV32IM
YOLO layer-12 representative convolution tile used by the DOT4 experiment.
The working data is 5x5x512 INT8 input and 4x3x3x512 INT8 weights, exceeding
DCache capacity. The timed run computes one central output position for four
channels (18432 MAC), and checks exact output against scalar reference.
It passes with 163101 architectural cycles / 129594 retired; TCM uses 148113
cycles. The marker window's 557 D refills and 105 dirty writebacks show actual
capacity/conflict traffic. Initialization and reference computation occur before
the window and influence its cache state; this is not a cold-cache or full-network
latency claim. Whole-run D totals are 2271 refills, 955 writebacks, 18168 read
beats and 7640 write beats, all checked for conservation.

The earlier f9b5dd8 CoreMark/AI cache measurements were 379036/222184 cycles.
The pre-board software fix for 32-bit CPI-print overflow links libgcc and changes
image/data placement, producing the updated table. No cache performance RTL
change is credited for that difference. TCM timed counters are unchanged.

ModelSim compatibility reproduction:
`verification/modelsim/run_cache_compile.ps1` (configure MODELSIM_HOME).
It requires `CACHE_MODELSIM_COMPILE_ELAB_PASS`, errors=0/warnings=0, and makes no
CPU execution claim. WSL basic/directed/workload gates passed after declaration
and width changes. Shared DDR arbitration, refresh, DMA and board bandwidth
remain outside the BFM's scope.
