# R15 CPU + NPU + HDMI Detection System

Board-verified system snapshot, 2026-11-04. Device: Logos2
PG2L200H-6-FBB676. CPU 125 MHz, NPU 100 MHz, application/DMA 200 MHz,
native DDR interface 125 MHz. The video path is RGB565, 1280x720 at 60 Hz.

PC camera -> PC HDMI -> board HDMI IN -> DDR -> NPU -> CPU result handling
-> eight hardware rectangles and software class/confidence text -> HDMI OUT.
The model is **YOLOv8n COCO80 object detection**, not a face-trained model.

The CPU uploads an 882-word NPU program once. In each continuous inference
cycle the NPU executes the graph, then the CPU handles completion/results and
publishes display metadata. CPU support and all selected RTL are frozen.

## Included Files

| Path | Contents |
| --- | --- |
| `project/D750_LCD_TOUCH.pds` | Original PDS 2025.2 ADS project |
| `project/snapshot`, `project/reused`, `project/rtl`, `project/*.fdc` | Frozen RTL, generated IP, init data and constraints |
| `bitstream/colorbar2hdmi_ddr_test.sbit` | Exact programmed native bitstream |
| `physical/colorbar2hdmi_ddr_test_pnr.adf` | Final routed database |
| `firmware/` | Selected FreeRTOS ELF/APP/BIN, loader and link maps |
| `software/freertos/source/` | Complete selected application, port, startup and CoreMark sources |
| `software/vendor/` | Included FreeRTOS and FatFs/SD dependencies |
| `sdcard/` | GUI/font assets, packed model weights, NPU program audit copy and current firmware |
| `tools/` | Package verification, software tests/build, project preparation, camera and UART tools |
| `evidence/` | Physical qualification, timing reports, local tests and raw board UART records |
| `verification/full74/` | Selected simulation snapshot, oracle inputs, result and PASS log |
| `PROVENANCE.json`, `PACKAGE_MANIFEST.json` | Original identities and complete package inventory |

## Latest Software Fixes

The CPU benchmark page has start/stop inference controls. Starting a CPU test
stops continuous inference, drains the current frame and only then enters the
two CoreMark measurement windows. Inference stays stopped until restarted.
Stopping inference clears both rectangles and class/confidence text; the last
in-flight frame cannot republish the old boxes. The user confirmed this on
the board. Both CoreMark modes and inference restart passed on the final image.

## Verification

```powershell
python -B tools/verify_package.py
python -B tools/verify_software.py --gcc C:/msys64/mingw64/bin/gcc.exe --label build_verify
```

The first command is read-only and checks every packaged SHA256 and the PDS
input references. `--deep` also decompresses and verifies large evidence.
The software tests exercise the real C service/UI/renderer with host hardware
stubs, including the final-frame stop race, CRC failure and NPU drain timeout.

Rebuild the selected software with xPack RISC-V GCC 15.2.0:

```powershell
python -B tools/build_firmware.py --toolchain D:/riscv_toolchains/xpack-riscv-none-elf-gcc-15.2.0-1/bin --label build_repro
```

Outputs appear in `software/freertos/build_repro/`. Prebuilt board-qualified
firmware remains in `firmware/`; an ELF rebuilt at another path can differ in
debug information. The application and UART bundle can be compared separately.
The packaging check rebuilt both and reproduced the selected APP and BIN
byte for byte; see `evidence/PORTABILITY_CHECK.json`.

Open `project/D750_LCD_TOUCH.pds` in PDS 2025.2 ADS, build 211867. Its input
paths are relative. To prepare a separate build directory and local Tcl:

```powershell
python -B tools/prepare_project.py --output D:/PDS_builds/R15_clone --stage synthesize
```

Preparation does not run EDA. Launch the printed Tcl command explicitly.
`--stage compile` checks elaboration; `--stage physical` selects the recorded
normal-mode seed5/decongestion3 settings, 4 synthesis threads and at most16
physical threads. New implementations require fresh timing qualification.
`project/run.tcl` is the original source-bound script with historical absolute
paths; use the prepared Tcl on a different computer.

## Board Use

Install Python `pyserial`, and use COM7/921600 with DTR/RTS disabled. HDMI input
must be 720p60. Required model and GUI resources are under `sdcard/SYSTEM/`.
The provided `FREERTOS.BIN` is an **XSFWDDR1 staged UART bundle**; copying it to
SD does not make it autoboot. The repository upload does not change the board,
Flash, or SD card. The frozen Boot ROM remains part of the FPGA project.

```powershell
python -B tools/board_session.py firmware --firmware firmware/FREERTOS.BIN --label download --seconds 22
python -B tools/board_session.py command --command l --label infer --seconds 3
python -B tools/board_session.py command --command x --label stop --seconds 2
```

Run board commands only when the board/UART is available. Before replacing
running firmware, stop inference and verify idle, or reprogram the exact bit
to FPGA SRAM. The session helper uses the shared board lock. UART commands:
`n` single inference, `l` loop, `x` stop/clear, `s` status/detections,
`c` CPU test with automatic NPU stop, `r` CPU report, `v` toggle labels.

The original PC camera HDMI helper is included as `tools/camera_hdmi.py`.
Its monitor/camera selection must match the target PC. It is independent of
the FPGA video path and is not started by any package verification command.

## Recorded Qualification

- Complete 74-operator nominal simulation with video and application200:
  **5,830,330 NPU cycles**, four detections, **17,555,200 output bytes** checked.
- Whole-system synthesis: **89,153 LUT / 112,783 FF / 311 BRAM36eq / 538 APM**.
- All12 internal slow/fast setup, hold, recovery, removal, skew and minimum
  pulse-width summaries pass. Global setup minimum +0.015 ns, hold +0.016 ns.
- Same-clock slow setup: CPU125 +0.436 ns, NPU100 +0.044 ns,
  application200 +0.073 ns, nativeDDR125 +0.471 ns, video74.25 +4.475 ns.
- Both payload families have complete independent routed delay bounds;
  no vendor DDR/PHY timing checks are waived.
- User confirmed live HDMI camera, detections, readable class/confidence
  labels, working CPU test controls, and removal of boxes/text after stop.
- Final interactive CPU-page CoreMark: performance625.998/s,
  validation625.334/s,11000iterations each, expected CRCs, IRQ/touch enabled.
  Earlier home-page scores use a different GUI workload and are not directly
  comparable. Live inference is about17.7FPS, depending on scene/load.

The small positive physical margins are recorded as measured. External
MS7200/MS7210 PCB I/O budgets, long-term PVT endurance and numerical board
accuracy against a software inference oracle are not claimed qualified.
No temporal box smoothing is enabled. Labels refresh asynchronously on odd
physical RGB565 rows so NPU input rows stay unchanged.

Large native timing/netlist/SDF evidence is losslessly stored as `.gz` to fit
GitHub's per-file limit. `python tools/restore_artifacts.py --output build_evidence`
restores it and verifies the original SHA256. This does not rebuild hardware.
Historical qualification JSON retains its original paths and status values;
the package-level `RELEASE.json` describes this combined board-tested delivery.
Third-party notices/licenses remain with their original sources and the parent
repository. PDS-generated IP requires the corresponding vendor toolchain.
