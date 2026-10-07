# Competition AI Application Route

This document retains the original 160/320 planning comparison. The pre-board
candidate now fixes **320x320** and has a reproducible INT8 host golden with
original Darknet cross-check. See [yolo-host-golden.md](yolo-host-golden.md) for
current conversion, quantization, fixtures and remaining integer/accuracy limits.
Optional DOT4 results are in [the controlled experiment](../verification/int8-custom-experiment.md).

Final candidate: **INT8 YOLOv3-tiny detection**, initially 160x160 RGB for
resource planning, with 320x320 retained for the accuracy/latency tradeoff.
Application: camera detection, UART/display bounding boxes and GPIO control.
micro_speech is an official-model runtime milestone, not the final demo.

## Candidate Budget

Architecture: pjreddie/darknet revision
f6afaabcdf85f77e7aff2ec55c020c0e297c77f9, cfg/yolov3-tiny.cfg, public-domain
Darknet license. Config SHA256:
182fbda38d0597ebe2950ac46ad7a8debb4b1647537e1fdfe8f2fa27f28d0f4e.

The source cfg uses 416x416 and 80 classes. Planning changes input dimensions
only; retaining 80 classes is a conservative budget before task-specific
retraining. Quantized weights, calibration, mAP, accuracy and FPS are not yet
validated. This is a route decision, not a working YOLO inference claim.

analyze_yolo.py parses the actual cfg and generates
[the layer budget](../verification/yolov3-tiny-plan.json).
These are static architecture estimates, not measured FPGA data.

| Planning item | 160x160 | 320x320 |
| --- | ---: | ---: |
| Input INT8 bytes | 76800 | 307200 |
| Convolution MACs, one multiply-add = one MAC | 411609600 | 1646438400 |
| INT8 convolution weights | 8845488 | 8845488 |
| Folded INT32 biases | 14776 | 14776 |
| Peak materialized live INT8 tensors | 512000 | 2048000 |

Liveness includes producer output, inputs alive through the consuming layer,
retained route tensors and both detection outputs. Serialized execution, no
alias reuse. Excludes convolution scratch, alignment, quantization tables,
frame double-buffering, DMA and detection/NMS workspace. This is not a tensor
arena measurement or a total DDR allocation. The final export needs a new
lifetime report including these allocations.

Operators: 3x3/1x1 INT8 conv with INT32 accumulation, folded BN, requantization,
leaky ReLU, max pool, nearest-neighbor upsample, route/concat, detection decode
(sigmoid/exp, anchors) and NMS. Decode can remain on CPU with a separately
validated fixed-point or software-float reference. The current micro_speech
kernels do not cover the entire detector operator set.

| Most expensive layer, at 160x160 | MACs | Fraction |
| --- | ---: | ---: |
| Layer 12: 5x5, 512 -> 1024, 3x3 conv | 117964800 | 28.66% |
| Layer 21: 10x10, 384 -> 256, 3x3 conv | 88473600 | 21.49% |

Together these are 50.15% of convolution work. Expected acceleration target:
tiled 3x3/1x1 INT8 MAC array, local weight/activation reuse and burst DMA.
A four-lane CPU dot is a smaller experiment, but cannot eliminate external
memory and convolution throughput requirements.

## Memory and CPU Feasibility

64 KiB TCM cannot hold even one 160x160 RGB input. Weights exceed 16 KiB DCache
by orders of magnitude. Plan at least 16 MiB usable external address space and
prefer >=32 MiB available DDR for application, activation/frame buffers and
software. Actual capacity is a board input. Cache serves CPU/control and local
working sets; inference needs tiled reuse/burst transfers.

At ten frames/second, reading INT8 weights once per frame alone is about
88.5 MB/s, before activation traffic. This is a budget, not measured bandwidth.
The current independent-port cache BFM does not represent shared DDR arbitration
or refresh.

CPU-only YOLO is a correctness/reference path. Even one MAC per cycle costs
411.6 million cycles/frame at 160. Current scalar dot/conv costs 12.08/17.35
cycles per MAC on small TCM kernels. Extrapolating those directly to YOLO is not
a measured latency. No clock/FPS claim is made before PDS and board evidence.

## Acceptance Gates

1. Export pinned INT8 weights, record licensing/calibration data, quantization,
   golden detections and accuracy. Validate 160 resolution; use 320 or retrain
   if detection quality requires it.
2. Cover conv/leaky/pool/route/upsample and postprocessing with host/RV32 golden
   comparisons; define tensor and DMA layouts.
3. Integrate uncached MMIO and shared-memory arbitration into a distinct
   competition_cache configuration; specify CPU/DMA cache ownership.
4. Compare packed-dot or tiled convolution against RV32IM with packing/transfers
   included; require application benefit and eventual PDS timing/resources.
5. Add sensor/display and measure latency/accuracy on target hardware.

Performance configuration remains TCM, direct redirect/MUL bypass on,
predictor off. Full-feature cache/DDR/AI is a separately planned configuration,
not yet an integrated board system. The stable TCM top remains the first board
bring-up target.

Reproduce the static budget after prepare_model_sources.sh:

~~~bash
python3 verification/ai_model/analyze_yolo.py \
  --cfg .build/darknet/cfg/yolov3-tiny.cfg --size 160 \
  --output .build/yolov3-tiny-plan.json
~~~
