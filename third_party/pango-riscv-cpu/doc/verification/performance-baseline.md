# Performance Measurement Baseline

Date: 2026-10-02
Scope: `riscv_core` + `top_tcm_axi` TCM, RV32IM, Machine mode, MMU off

## Measurement contract

The architectural counters are the source of truth for benchmark intervals:

```text
cycles  = delta(mcycle)
retired = delta(minstret)
CPI     = cycles / retired
```

The CoreMark port samples `mcycle` and `minstret` immediately before and after
CoreMark's timed `iterate()` region. It also emits `dscratch` profile markers
around that same final benchmark call, after any automatic iteration probing.
It prints the architectural interval as
`COREMARK_METRICS cycles=... retired=... cpi_x1000=...`; `cpi_x1000` is CPI
multiplied by 1000 using integer arithmetic. The WSL and ModelSim harness
metrics remain useful for debugging, but their absolute counters include
startup, output, and shutdown activity and must not replace the interval.

The current baseline exposes 32-bit low/high machine counter CSRs and their
read-only aliases. The CoreMark smoke run is short enough that 32-bit wrap is
not a factor. Longer FPGA runs must either bracket the interval below one
32-bit wrap or extend the measurement code to combine the high halves.

The active TCM competition configuration also enables the measured
`SUPPORT_MUL_E1_BYPASS=1` dependency-forwarding path. The generic core default
remains disabled; see [`mul-e1-bypass-experiment.md`](mul-e1-bypass-experiment.md)
for the controlled comparison and acceptance evidence.

## Profiling contract

The verification harnesses also report diagnostic event counts for issue,
retirement, LSU and pipeline holds, divider and CSR holds, load/store/multiply
/divide/CSR issue, branch requests, taken branches, redirects, interrupts, and
issue blocking. These are sampled from existing RTL control signals and are not
architectural CSRs. They are useful for comparing the same workload across
revisions, but the architectural `mcycle`/`minstret` interval remains the
performance comparison authority.

`PROFILE_MARKERS=1` is the default for the simulation CoreMark build. Set it
to `0` for a board image or environment that does not implement the simulation
`dscratch` marker protocol. `build_fpga_coremark.sh` does this explicitly so
the board-facing image contains no simulation-control marker instructions. In
simulation, the markers are outside the `iterate()` function body but inside
the current architectural `mcycle`/`minstret` interval, so they add fixed
harness overhead. Relative to the previous marker-free binary, the one-iteration
architectural report changes by 26 cycles and 10 retired instructions while all
CoreMark CRCs remain unchanged.

The exact event definitions, four deterministic int8 workloads, and their
recorded results are in [`ai-microbench-baseline.md`](ai-microbench-baseline.md).

## Pinned source and port

- Source: EEMBC CoreMark
- Pinned source commit: `1f483d5b8316753a742cbf5590caf5bd0a4e4777`
- Unmodified benchmark sources: `third_party/coremark/`
- RV32IM TCM port: `verification/coremark/`
- Link address: `0x00002000`
- TCM size: 64 KiB
- ISA/ABI: `-march=rv32im_zicsr_zifencei -mabi=ilp32`
- Compiler optimization: `-O2`
- Data mode: static 2 KiB CoreMark block, one context

The port uses `mcycle` for timing, `minstret` for retirement counting, and
the existing `dscratch` simulation-control CSR for character output and exit.
The startup file initializes `sp` to `0x0000fff0`, calls `main`, emits a
harness completion marker, and then requests simulation exit.

For a board-facing image, use `OUTPUT_DEVICE=competition-uart`. This selects
the same UART TX/status MMIO map as `competition/competition_peripherals.v`
(`0x10000000` and `0x10000004`) while leaving the benchmark algorithm and
counter interval unchanged. `verification/coremark/build_fpga_coremark.sh`
builds a performance-seed ELF and MEMH image and records the source commit,
iteration count, clock assumption, and disabled profile-marker setting. The
simulation-only default remains `OUTPUT_DEVICE=sim`, so existing
dscratch-based runners are unchanged.

## Reproduce the smoke run

WSL/SystemC/Verilator:

```powershell
Push-Location C:\
try {
  wsl.exe -d Ubuntu-A -- env -i `
    HOME=/home/shixin `
    PATH=/home/shixin/.local/riscv-tools/usr/bin:/usr/bin:/bin `
    ITERATIONS=1 RUN_TYPE=validation TEST_TIMEOUT_SEC=600 `
    bash -lc 'cd /mnt/a/ultraembedded-riscv; bash verification/coremark/run_wsl_coremark.sh'
}
finally { Pop-Location }
```

Windows/ModelSim SE-64 2020.4:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File .\verification\coremark\run_modelsim_coremark.ps1 `
  -Iterations 1 -RunType validation -ClockHz 1000000 -MaxCycles 2000000
```

The two commands build the same ELF and use the same `2K validation` seeds.
The manifest regression is independent and must still be run after RTL or
verification changes.

## Observed smoke result

Both environments produced the same CoreMark correctness values before and
after the direct branch-redirect latency experiment. The software interval is
bounded by the CoreMark port's `mcycle` and `minstret` reads:

| Revision | Cycles | Retired | CPI x1000 |
| --- | ---: | ---: | ---: |
| Before redirect experiment | 423,772 | 315,440 | 1,343 |
| Direct redirect baseline, predictor off | 384,726 | 315,440 | 1,219 |
| Direct redirect + MUL E1 bypass, predictor off, marker-free | 375,330 | 315,440 | 1,189 |
| Same CPU configuration, workload markers enabled | 375,356 | 315,450 | 1,189 |
| Predictor redirect enabled | 410,143 | 315,440 | 1,300 |

The direct redirect revision reduced the one-iteration smoke interval by 9.21%.
The MUL E1 bypass reduces the active direct-redirect interval by a further
2.44% with unchanged retired count and correctness values. The predictor
redirect experiment then increased the interval by 6.59% relative to the
direct-redirect baseline. These are controlled smoke comparisons, not a
reportable CoreMark score.

Both environments produced the following CoreMark correctness values:

```text
2K validation run parameters for coremark.
CoreMark Size    : 666
seedcrc          : 0x18f2
[0]crclist       : 0xe3c1
[0]crcmatrix     : 0x0747
[0]crcstate      : 0x8d84
[0]crcfinal      : 0xe3c1
COREMARK_METRICS cycles=375356 retired=315450 cpi_x1000=1189
WSL_WORKLOAD_PROFILE cycles=375321 ...
MODELSIM_WORKLOAD_PROFILE cycles=375321 ...
```

The architectural values match exactly across WSL/SystemC/Verilator and
Windows/ModelSim. The two harnesses can differ by one sampled issue/retire event
because they observe the marker write on adjacent simulator phases. That
sampling difference is diagnostic only; it does not alter `mcycle`, `minstret`,
the CRCs, or the workload cycle window.

The one-iteration smoke run also prints `Total time (secs): 0` and the
official CoreMark source reports that the minimum ten-second reporting rule
was not met and consequently prints `Errors detected`. The two runners now
classify that exact short-run validity notice separately from CRC or port
errors. This is intentional: the result proves the workload, CRCs,
bare-metal port, TCM image path, and counter interval, but it is **not** a
reportable CoreMark score.

## Formal benchmark status

Pre-board update: long-interval CPI reporting now uses 64-bit multiplication
before division. The old 32-bit cycles*1000 overflowed above 4294967 cycles.
A 16-iteration dual-environment run reports 6007495 cycles, 5048919 retired and
cpi_x1000=1189; one-iteration architectural counters remain unchanged.
The FPGA UART startup returns to WFI, not simulation-exit CSR writes. The image
default is 3000 iterations at an assumed 50 MHz; actual clock and >=10 seconds
must still be verified on hardware. Counter intervals must remain below 2^32
cycles because this port samples the low halves. The integer time/Iterations
per second text is rounded down; formal reporting must use exact cycles and
the measured clock rather than that rounded value.

The 2026-10-04 rerun matches the marker-enabled architectural baseline in both
simulators. New scoreboard partitioning attributes all 20,832 timed dependency
cycles to load RAW. See [timed-bottlenecks.md](timed-bottlenecks.md) for overlap
rules, control/load-use ranking and the decision to accept no performance RTL
change in this round. Cache workload evidence is in
[cache-functional-evidence.md](cache-functional-evidence.md).

No formal CoreMark score or CoreMark/MHz result is claimed yet. A reportable
run must use the official performance seeds, run for at least ten seconds, and
use a real target clock frequency. RTL simulation is suitable for smoke and
correctness checks, but a ten-second benchmark run is expected to be measured
on the FPGA or another appropriately timed platform. The future report must
include the FPGA clock, clock constraints, exact compiler flags, iterations,
cycles, retired instructions, CPI, and the resulting CoreMark score.
