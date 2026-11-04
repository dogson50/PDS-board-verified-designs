# CPU Detection Labels: Selected R4

2026-11-04. Completed CPU-only class/confidence display beside the eight
hardware rectangles. The board is left in continuous inference with labels ON.
The user confirmed the text is clear, positioned correctly and has no flicker
after the refresh-rate adjustment.

## Selected Artifacts

- Firmware: `build_r4/FREERTOS.BIN` (volatile UART bundle, not SD autoboot).
- Firmware source identity: `FIRMWARE_RESULT.json`.
- Final qualification and raw-evidence references: `RESULT.json`.
- Local tests: `local_r4/RESULT.json`.
- Frozen source/tests/scripts: `selected_r4/`.
- Recheck recorded evidence: `./collect_evidence.ps1` (no board accesses).
- Previous R8, intermediate R2/R3 sources and all measurement logs preserved.

The routed R15 bitstream remains byte-identical:
`e150dc5b194721b997bbab0928aa8b5768a215725f185b2727ed959d9d293d36`.
No RTL, CPU core, clock, Flash or SD image changes. CPU125/NPU100/app200/DDR125.
The original PC camera HDMI source remains unchanged.

## Implementation

`source/app/detection_labels.c` renders the 80 standard COCO class names and
Q16 confidence rounded to percent. Metadata and clipped positions come from
the same result records used by `npu_service.c` for the hardware boxes.
A low-priority RTOS task prepares glyphs when detection results change,
rotates through three video banks and delays eight milliseconds between banks.
It pauses for CPU benchmarks. UART `v` toggles text; `s` reports detections.

The frozen RGB565 NPU camera reader fetches only even physical source rows.
Text writes only odd rows, with 64-byte-aligned cache lines wholly within those
rows. FENCE.I publishes writes through the frozen CPU L1 implementation.
Host tests verify every even-row word stays unchanged in all three banks,
including edge/overlap/empty-result cases and all 80 class-name lengths.
NPU service, metrics and GUI regressions also pass.

## Measured Overhead

Sequential live-camera measurements using the same selected R4 firmware:

| Window | Labels | FPS | Mean start-to-overlay time |
| --- | --- | ---: | ---: |
| Initial ON, 208 inferences | ON | 17.747 | 55.994 ms |
| OFF, 208 inferences | OFF | 17.767 | 55.942 ms |
| Final ON, 352 inferences | ON | 17.741 | 55.999 ms |

Final ON/OFF difference: 0.146% lower FPS and 57 us greater average latency.
These are live-scene measurements, generally one to three boxes, not an
identical-image benchmark or a worst-case eight-box guarantee.
FPS includes scheduling gaps. Latency ends at rectangle MMIO commit;
asynchronous text completion and display scanout are not included.

The original one-millisecond refresh implementation measured about 17.1 FPS;
the four-millisecond intermediate measured about 17.47 FPS. They were replaced
to reduce repeated video DDR writes and cache maintenance.

## Box Flicker Observation

The user reported box flicker although text remained stable. A/B testing
included explicit stop/start commands that intentionally clear boxes.
After restoring uninterrupted inference, sixteen one-second detection samples
all contained one `person`, confidence 80-90%, with changing coordinates
(left 18-64, right 1096-1174). All captured NPU/video errors were zero.
This does not establish that every intervening inference retained the target.

The frozen overlay uses pending/active lists and swaps the complete active list
at VS. BEGIN clears only the pending list; normal replacement does not clear
the visible list first. The software currently displays raw frame detections,
without target association, coordinate smoothing or missed-detection hold.
Coordinate jitter can therefore appear as flashing edges. A CPU-only temporal
filter could address this without rerouting, but it has not been applied or
qualified here. Confidence-threshold crossings of other targets remain possible.

The model remains COCO80 object detection, not face-specific detection.
Hardware numeric accuracy against software inference has not been established.
`label_max_us` includes task preemption, not continuous CPU blocking time.

## Resume

No active tool sessions or UART ownership remain. Continuous board inference
continues independently. The final firmware was downloaded over UART only;
the existing SD autoboot image still contains the previous firmware.
