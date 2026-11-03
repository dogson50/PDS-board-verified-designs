# R12 CPU125 / NPU100 / Application-DMA200 Handoff

Frozen integration candidate `I10C_SOC_SELECTED_R12`, exported 2026-11-03.
Target: Pango Logos2 PG2L200H, speed -6, FBB676, PDS 2025.2 ADS.
CPU 125 MHz; NPU 100 MHz; application/DMA 200 MHz; native DDR 125 MHz.
The legacy name `soc_clk_170` denotes the actual 200 MHz application clock here.

## Qualification

| Evidence | Result |
|---|---|
| Whole-system quick synthesis | 88,466 LUT; 112,029 FF; 312 BRAM36eq; 541 APM |
| Whole-system setup summaries | All nonnegative; application +0.218 ns, NPU +0.471 ns, CPU +0.580 ns |
| Selected NPU standalone synthesis | 63,177 LUT; 80,974 FF; 208.5 BRAM36eq; 537 APM |
| Fresh source-bound full74, nominal200 + modeled video | PASS; 5,996,172 NPU cycles; 74 operators; 4 detections; 17,555,200 verified bytes |
| Concurrent INT8 capacity | 1,024 independent products per NPU cycle |
| CPU/support regression | Verified earlier evidence reused by byte-identical source binding; no fresh CoreMark run claimed |
| Physical implementation | Interrupted by user for transfer to another computer; not routed/timing qualified |

Synthesis still reports vendor DDR/PHY hold -0.006/-1.288 ns and dedicated skew
-0.252/-0.368 ns. These are NOT waived. Physical implementation must close every
applicable setup, hold, recovery, removal, skew and pulse-width check in both
corners. No bitstream or board qualification is included.

The full74 DDR/video model is not board-calibrated and does not instantiate the
vendor DDR controller. Its one-time upload is outside the measured run window.
P180 bank-native experiments are excluded from this package.

## On The Other Computer

Install licensed PDS 2025.2 ADS and Python 3.11 or newer. Use the same tool build
for comparable synthesis. No WSL is needed for synthesis/place/route.
After cloning this branch or extracting the portable ZIP, open PowerShell here:

```powershell
python handoff.py verify
python handoff.py prepare --build-root D:/PDS_builds/R12_HANDOFF
python handoff.py run --build-root D:/PDS_builds/R12_HANDOFF --pds-shell D:/pango/PDS_2025.2-ads/bin/pds_shell.exe
```

Choose a new build directory and the actual local PDS executable path. The last
command runs four-thread synthesis followed by normal place/route with a maximum
of 16 supported threads. Seed5, decongestion, hold repair100/50ps and full timing
exception reporting match the original flow. Bitstream generation is disabled.
Keep this machine's EDA work exclusive during physical implementation.

The supported automated path rebuilds synthesis from exact frozen RTL. The
original synthesis ADF is included for identity/reference and optional expert
reuse; an untested portable ADF-import flow is not claimed. Incomplete route
progress is not a transferable routed checkpoint.

For separate stages:

```powershell
python handoff.py run --build-root D:/PDS_builds/R12_HANDOFF --pds-shell D:/pango/PDS_2025.2-ads/bin/pds_shell.exe --stage synth
python handoff.py run --build-root D:/PDS_builds/R12_HANDOFF --pds-shell D:/pango/PDS_2025.2-ads/bin/pds_shell.exe --stage route
python handoff.py collect --build-root D:/PDS_builds/R12_HANDOFF
```

Do not run the first combined command and then repeat synthesis in the same
directory. Logs are preserved; reruns use new build directories. Collection
requires actual zero unrouted/overused nets, complete all-corner reports and
nonnegative exception samples. A parent exit0 or a DONE marker alone is not PASS.

## Contents And Identity

- `frozen/`: all original manifest inputs, including RTL, vendor IP wrappers,
  memory initialization, exact constraints and original synthesis Tcl.
- `handoff.py`: checks all package hashes and relocates only project/source path
  references in the generated Tcl. RTL, memory and constraint bytes stay exact.
- `artifacts/`: original synthesis ADF and losslessly compressed raw reports and
  gate netlist, with uncompressed SHA256 values in `PACKAGE_MANIFEST.json`.
- `evidence/`: source/result bindings, full74 log/result, test firmware,
  synthesis results and interrupted-route records.
- `PACKAGE_MANIFEST.json`: package hashes, original source identity and metrics.

`frozen/run.tcl` and historical evidence contain original computer paths. Run
through `handoff.py`, which prepares relocated build Tcl. All runtime source and
memory paths resolve within the prepared build. Some manifest inputs are retained
historical references; only `run.tcl` defines the production compilation set.
The `reused/` directory does not enable the abandoned CPU ADF reuse strategy.

Full74 test firmware is retained under evidence; it does not replace the frozen
SoC boot image. Runtime NPU software and board integration need their own board
qualification after physical timing succeeds.
