# R15 Routed Implementation And Native Bitstream

2026-11-04 10:07 Asia/Shanghai. The original R15 mode3 route, optimization,
all-corner internal timing, complete independent payload bounds, native bit
generation and archive are complete. No board programming or publication.

## Deliverable

Native programming file: `archive/colorbar2hdmi_ddr_test.sbit`.

- Size: 9,188,552 bytes.
- SHA256: `e150dc5b194721b997bbab0928aa8b5768a215725f185b2727ed959d9d293d36`.
- Original final routed database SHA256:
  `9273658b61ead57e59fe36fb80154dc3178a70948252cbbbdc7e4c8962eb48a1`.
- Source manifest SHA256:
  `bee066be1eb8e0f70adebeb9793adb4ed6afe087fa49185d1b929929b2136fde`.

The archive contains 625 hash-verified files (1,276,409,366 bytes), including
all 607 frozen physical inputs, final database, project, native routed Verilog
and slow/fast SDF, timing reports, route logs, bit log and qualification records.
`RESULT.json` maps every original file to its archived copy and SHA256.

## Actual Native Completion

ALL-network iterations904:113 ->905:2 ->906:0. Native route completed09:34:56
with212000/212000nets; route optimization completed09:36:54 with229091/229091.
Report Timing completed09:39:09. The historical collector's general-network
zero at886 alone was not used as proof of complete routing.

PDS completed native programming-file generation10:04:52, process exit0
recorded10:04:54. P254's old collector searched only `*.bit` and asserted
after the tool had successfully written `*.sbit`. P267 verified the original
success log, process, native output and frozen implementation, then collected
the existing file without any EDA rerun or renaming its native format.

Original RTL, constraints, launch router parameters and final routed database
are unchanged. The proposed slack weight70 was never applied.

## Routed Timing

All twelve slow/fast Setup, Hold, Recovery, Removal, Skew and Minimum Pulse
Width summaries pass, with zero failing endpoints in the reported summaries.
No vendor DDR/PHY checks are waived.

| Same-Clock Slow Setup | WNS (ns) |
| --- | ---: |
| CPU125MHz | +0.436 |
| NPU100MHz | +0.044 |
| Application/DMA200MHz | +0.073 |
| NativeDDR125MHz | +0.471 |
| Video74.25MHz | +4.475 |

The legacy STA name `soc_clk_170` denotes the actual application200MHz domain.
Global worst Setup is+0.015ns (DDR/PHY); global worst Hold is+0.016ns.
These are positive but small margins, not an endurance or board qualification.

## Complete Payload Bound

Printed exception-path samples alone cover display0/128 and overlay1/52.
The original incomplete-coverage result remains preserved under P263.
P264 exported native Verilog and SDF from byte-identical copies of the FINAL
optimized database. P265 R2 independently traced every live RAM output to all
180 destination FF D pins, verified both clocks, source/device/constraint
sections and all native memory banks, and conservatively summed routing PORT
and cell IOPATH maxima. This includes RAM WCLK-to-RDO write-published data,
not merely read-address paths. Both corners meet the original4ns bound.

| Family | Endpoints | Paths | Slow Maximum (ns) | Fast Maximum (ns) |
| --- | ---: | ---: | ---: | ---: |
| Display upper FIFO | 128 | 512 | 2.752 | 1.675 |
| Overlay config FIFO | 52 | 52 | 2.474 | 1.466 |

The overlay has49 distinct live native RAM output pins shared across52
destination bits; every live output and every destination is covered.
Native exception translation is not claimed to have been repaired. The exact
same routed paths satisfy the required bound by independent complete evidence.
No wider delay budget, false path or multicycle was introduced.

CPU No-path warnings for instruction AW/W/B constraints correspond to absent
native write-channel objects; instruction AR/R remain live. The remaining
command-FIFO warning is an existing nonmatching exclusion, not a waived bound.
See P266_R15_PHYSICAL_QUALIFICATION_R1/QUALIFICATION.json for the source-bound
warning dispositions, all timing checks and independent native completion audit.

## Function And Resources

Frozen-source full74 remains PASS:5,830,330NPU cycles,74operators,4detections,
17,555,200verified output bytes and zero reported video underflows. This is
1,080cycles faster than R14. CPU/CoreMark support sources match the tested
R11 regression byte for byte; this is evidence reuse, not a new board test.
Synthesis resources remain89153LUT/112783FF/311BRAM36eq/538APM, with1024
simultaneous independent signedINT8 products. No RTL change occurred in this
monitoring, export, qualification or bit-generation work.

External MS7200/MS7210 chip/PCB input/output budgets and actual face-model
accuracy remain unqualified. No new board-level claim, Flash/SD operation or
publication is made.
