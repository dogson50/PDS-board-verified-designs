# ADR-06: Independent video producer, display and inference

## Contest Demo Decision, 2026-11-03

The latest user instruction supersedes the offline-only phase below. Freeze
COCO80 Graph74, CPU125/NPU50 and existing class/confidence/DFL/NMS arithmetic.
Face feasibility assets remain preserved and migration is paused. The current
isolated candidate is `raw_fcs_repair_r1/demo_continuous_r1`; R2/R5 stay FAIL.

R5 stopped because strict software made staged CRC rejection fatal. The held
39 starts =37 frame_done +2 real abort ACK,37 clean commits,0 failed commits,
2 actual CDC filters,rawCRC2/stagedCRC1 and no RX_ER/malformed/slot/AXI faults
support recoverable *containment*, not a repaired PHY or a general CRC waiver.
Keep paired RTL packet veto and parser/W0 ownership unchanged. For interval
raw R,staged S,filtered F require max(R,S)<=F<=R+S and staged reject=S.
Then raw-only=F-S,staged-only=F-R,both=R+S-F. Require actual new abort ACK(s),
abort request=ACK,frame_done=clean_commit and starts=done+ACK+(0 or1 live frame),
with no abort pending or other fault. Cross-domain snapshot skew may settle
within the existing100ms rearm allowance; missing closure remains fatal.
Packet rejection counts and aborted-frame counts are explicitly distinct.

Only a recovery event requires host continuation ACK. Reuse InputFaultWindow
(8/32 network attempts,no3 consecutive); aggregate snapshots do not identify
individual aborted network IDs, so charge their latest possible contiguous
attempts conservatively. No normal-frame inference/display handshake is added.
On failure stop producer and request CPU stop at next health boundary, retain
first UART evidence/last clean scanout/real lock until STOP. No auto retry,
reset,reprogram or rollback. `duration_seconds=None` is until-stop;10s status,
900s checkpoint records without exiting. Detached existing field supervisor
and single LIVE_SERVICE.json are reused, not a second runner/lock framework.

Existing MDIO FSM now accepts exact001cc915(E)/001cc916(F), otherwise no writes.
E uses page7/exta4/reg1c control13/RX12/TX11; F retains d08/reg11TX8/reg15RX3.
RX-ID policy1 and TX-ID policy1 are unchanged. Both actual delay readbacks are
checked again after existing BMCR reset. MMIOa68 exposes full ID,a6c BMSR;
the parser snapshot expands26->28 words (identity090f1c0b). Real serial MDIO
tests cover both models/RX on-off,unknown/noACK/readback mismatch. External PCB
skew/straps/electrical signoff remains conditional; this is not production IO
signoff or proof of CRC physical origin. New RTL requires its own unique
Seed5/decon1 physical qualification; parent d7cc4f41 is retained unchanged.

Use existing N74_STAGE/DONE for latency breakdown. Prefix includes preprocessing
andop0/1; graph includes CPU scheduling and DDR waits; post is residual after
overlap; OSD includes health/UART overhead. Pure MAC versus DDR-wait cycles
cannot be separated by these counters. Distinguish USB/input/clean-commit,
HDMI raster/content-update,inference/OSD rates and source age. Start20 inputFPS;
after900s without fatal the same producer may change20->30FPS, with a timestamp
and count boundary in metrics. The native sender has30FPS ceiling while the
latest-frame producer initially paces20FPS. Neither is an inference-FPS claim.

### Reboot Recovery And Own Physical Qualification

The Windows reboot occurred after successful Map and before Place. Reused the
710.235s synthesis and55.422s dev_map_entry2 database; did not repeat either.
The unique Seed5/decon1 Place294.843s,Route289.344s (102203/102203 nets),
hold112.875s and STA120.766s completed. All eight timing groups have no failing
endpoints; slow/fast Setup margins are0.019/0.429ns and Hold0.052/0.039ns.
The19ps slow margin is the timed soc_clk125->npu_clk50 path from
u_video_diag/ui_bank/held[463] to control_cdc/u_rrsp/u_fifo/mem_6_x2x4/DIH;
data delay2.614ns=logic1.092+route1.522ns,clock skew-1.209ns. This thin
reported margin is a real limitation; no extra implementation was launched.
CDC,HDMI27x4,routed Boot INIT and153 unchanged pad bindings passed. The115
unconstrained ports and unverified external PCB skew remain limitations.
Own bitstream SHA256 is1372955c65d823bbba988a6f3e3188cae7fad433c3f6252d30af33ba42151f55;
firmware14644B SHA256 is6c882ac9b585c07812df013fe8f4ee17da264de6a9104ea48f7c6cf91b0e15b0.
The external candidate MANIFEST binds the routed ADF,RTL-inputs and constraints.

The authorized detached service started18:29+08:00 in
`C:/Users/xj_desktop/c10_async_demo_continuous_20261103_r1`. Actual PHY ID is
001cc916(F),status4000001f,delay readback01090019,BMSR79ad. Real CRC-filter/abort
recoveries have continued to later Graph74/OSD completions without resetting.
This demonstrates recovery on this running candidate,not a repaired physical
CRC origin or renewed tensor-numerical qualification. Current CameraSource
requests MJPG1280x720/30FPS; actual USB reads and content updates are about10FPS,
despite20FPS producer pacing. Preserve the running service; report this source
limit rather than claim20/30 actualFPS. Steady inference is about1.31FPS with
roughly810ms box-source age. Physical motion is confirmed below; tearing remains
unmeasured.

The same session exceeded900s without fatal and continued running; at900.719s
the existing producer changed20->30 pacing without restarting. The archived
990.781s metrics contain9969 sends,9947 clean commits,1295 complete Graph74/OSD
records and16 real CRC-filter/abort recoveries. Inference1.308FPS,content update
10.045FPS,USB reads10.064FPS,scan59.9997Hz;USB-read-to-ACK mean0.8662s and
box-source age mean808.2ms. This is a live checkpoint,not a terminal run result.
The independently copied journal contains1341 distinct input payloads/completed
records and actual class0 bbox changes; files were copied during operation,
so their ending counts differ from the earlier metrics snapshot. Originals
remain in the external candidate's board_acceptance_r1/checkpoint_15min.
The onsite user explicitly confirmed: background updates continuously and the
box follows after a delay. This is human visual confirmation,not a saved HDMI
video or a measured tear/conflict count. Keep those counts NOT_MEASURED and the
CRC physical origin UNKNOWN. Compact original receipts are in
evidence/C10_CONTINUOUS_DEMO_20261103_R1; only ACTIVE_PROGRESS tracks live status.

## Historical Audit And Prototype

Status: isolated prototype; latest board runs failed and clients have exited.
R13/09c4f5ac assets remain frozen; they are not an active service.

Final product requirement: a real single-class Face checkpoint must execute on
FPGA, with independently validated preprocessing, INT8 tensors, heads and DFL/NMS.
Latest audit authorizes parallel offline Face feasibility, with integration kept
separate from video. COCO80 class0 is person, never face. No weight/class/head/post
arithmetic is changed in this video prototype.

## Observed Contract

R13's host/firmware serialize video with inference. Its frozen synthesis entry
is `soc_parallel_agu_r3/synth.tcl`, below the 20261102 mirror repair experiment.
That entry still compiles video RTL from `rc2_video_diag_r1/source`.
No repeat Graph74 numerical qualification is required for this scheduling change.

The three physical DDR local ranges are 0x00000000, 0x01000000, 0x02000000,
each 0x00384000 bytes (1280*720*4, B/G/R/0). W0 uses concatenated bank/address;
the camera reader issues 360 even rows * 5120 bytes = 1,843,200 bytes.
NPU scratch/model transfers add 0x10000000; camera client 1 alone bypasses it.
Thus video and NPU scratch do not alias. Three indices are not three DDR ports.

`DMA4DDR_ctrl_v1` arbitrates eleven requesters round-robin and holds one owner
until `uiFDMA` completes. Reads/writes are serialized at this native interface.
W0/R0 request 80 256-bit beats (2560B); uiFDMA splits physical bursts at 16 beats.
NPU requests at most 16 beats. Keep this arbitration until a concurrent test
shows an actual deadline problem. HDMI consumes at 74.25MHz, 720p60; repeated
scanout costs 221.184MB/s even if input updates are only 1FPS.

Existing RFIFO latches the last clean W0 descriptor at S_RST, in vertical blank,
and emits its sequence through the pixel descriptor FIFO. It has no reservation
feedback. Existing RX advances a ring on every W0 done; it can overwrite a bank
still being read. Existing NPU lease instead pauses the parser, waits for quiet,
and releases only after preprocessing plus its DDR fence. Graph74 thereafter
does not need the video bank. R13 is safe under its tested stop-and-wait schedule;
removing host waits alone does not establish safe concurrent operation.

## Decision

One UI owner table issues a reserved W0 bank through a toggle offer. RX consumes
each offer once at admitted SOF. The bank remains reserved through final B or
the existing real abort/drain ACK. `pc_w0_admission` retains its existing error
handling. It additionally gates admission with the offer, not with NPU progress.

Display chooses a complete latest descriptor at the existing S_RST boundary.
Its old bank is released on that same boundary, after the preceding DDR read
has drained. NPU independently pins the newest unconsumed complete descriptor;
four-phase request/offer/release remains, without parser pause. UI prevents both
writers and display selection from racing an acquisition. NPU pins only through
preprocessing/fence, not the complete graph. Display/NPU may share read ownership.

There is one latest descriptor, not a queue. A pending descriptor may be reclaimed
only if neither displayed nor pinned. Exhaustion drops incoming frames at packet0;
the host continuously selects its latest USB sample, with at most one send in flight.
Bad/partial frames never become descriptors. No synthetic abort ACK or early reuse.

Each descriptor carries local commit sequence, network frame ID and commit time in
UI milliseconds. Capture time remains in the host journal keyed by network ID;
the unchanged CAM0 wire format has no exposure timestamp. OSD stages the actual
source sequence/timestamp; existing generation/ACK is retained. Pixel-domain
Gray-synchronized UI time expires boxes after 1500ms from source commit, and hides
boxes whose source is newer than the actual displayed descriptor. This permits
bounded, explicitly measured lag on a moving background; it is not tracking.

MMIO 0x720 stages the source timestamp; 0x724 stages the selected box's original
16-bit class_id and 16-bit confidence. 0x734 reads that metadata after display ACK.
All bbox/class/confidence records remain in CPU/UART evidence. Only coordinates
are transformed for rasterization. Model migration can add an actual Face class
policy upstream without redesigning video acquisition/ownership/display.

MMIO 0x738/0x73c/0x740/0x744 returns the UI-millisecond time, observed display
sequence, raster request count and distinct input-descriptor update count at
the same pixel-domain OSD ACK. These held values cross under the existing ACK
handshake. Firmware prints `N74_VIDEO` before its matching `N74_OSD` record.
Two ACKs measure scan FPS separately from actual descriptor-update FPS; neither
proves cable/panel visibility. The independent host journal measures inference
FPS and USB capture-to-ACK latency on one host monotonic clock. Physical target
lag and tearing remain board/visual acceptance items, not inferred zeros.
Network-ID versus local-commit gaps between completed NPU sources distinguish
uncommitted inputs from committed frames skipped by the latest-wins consumer;
USB samples overwritten before sending are counted separately. These interval
counts exclude stream edges and do not assert the cause of an input rejection.

The first board package retained the diagnostic snapshot handshake and stopped
on every raw/staged FCS change. Its first real run stopped before OSD at raw FCS
0->2. The retained-state readback showed staged FCS0, eight clean commits and no
AXI errors. The physical cause of that disagreement is still unproven; a global
fault count cannot identify which concurrent source frame is suspect.

The isolated repair therefore preserves both CRC checkers and moves the raw
decision into packet admission. `gmii_fcs_pair_gate` delays the raw EOF decision
one recovered-clock edge to align it with the shared stage's EOF; both decisions
must pass before the CDC publishes a good packet. A vetoed packet leaves the
existing parser/admission to reject the incomplete CAM0 frame and reclaim its
bank only after real abort/drain ACK. Firmware may report raw counter progress
without stopping only when built with this hardware contract. Staged FCS,
malformed-input, FIFO and AXI faults retain the stop policy. This contains the
observed divergence; it does not claim to fix its electrical or timing origin.

## Quantitative Budget And Acceptance

At 30 video inputs/s: 110.592MB/s W0 + 221.184MB/s R0 = 331.776MB/s.
Camera preprocessing costs 1.8432MB/inference; prior native graph read/write
traffic is approximately 129.006MB/inference (historical simulation, not a new
concurrent DDR measurement). At R13's 1.108FPS this estimates about 475MB/s total,
excluding CPU/DDR protocol overhead. CAM0 RGB565 wire payload is 55.296MB/s at30FPS.
Neither PHY theoretical bandwidth nor this estimate proves HDMI deadlines.

Directed acceptance uses real WFIFO/RFIFO/uiFDMA/native arbitration and the
existing AXI memory model: varying three-bank inputs while a reader pins a bank,
vblank selection, delayed B, bad-frame drain, dropped/reclaimed descriptors,
rearm, OSD generation/time expiry. Test traffic is synthetic and labeled SIM_ONLY;
it does not repeat model arithmetic or claim real camera/HDMI/FPS qualification.
Module synthesis and SoC synthesis precede a P&R decision. New RTL cannot inherit
09c4f5ac timing/board qualification. The user subsequently approved one R13
handover and30-second async acceptance. R13 was already stopped on its own
counter-delta failure; its original logs are preserved. One board client only.

## Reproduction

Use the existing Windows Python executable with `experiments/vision_async/run.py`:
`prepare`, `firmware`, `host`, `control --engine modelsim --attempt 1`,
`ddr --engine verilator --attempt 1`, `load --engine verilator --attempt 1`,
`osd --engine modelsim --attempt 5`, `host-test --attempt 4`, `health-test --attempt 1`,
`legacy-synth --attempt 1`, `async-synth --attempt 3`, `soc-synth --attempt 3`.
Attempts are new evidence directories; completed test
directories are never overwritten. The full DDR test's original frozen source
snapshot predates only the isolated OSD metadata/measurement extension; its
ownership/DMA/readout coverage is reused with the focused OSD regression.

`host.run_stream` runs only inside an already qualified, locked board session
after the existing weight loader. It accepts the existing R13 CameraSource and
RGB565 converter. The generated `async_sender.exe` adds transport completion ACKs
to the frozen native sender, enabling one frame in flight without NPU feedback.
`physical.py` binds only actual synthesized CDC endpoints and drives one
Seed5/decon1 candidate after the synthesis gate. No action opens a board client.
Its stages are `constraints`, `dev_map`, `place`, `route`, `route_optimize`, `sta`,
and `bitstream`, all with `--attempt 3`. Map entry3 corrects VM `_vname` export
aliases to ADF names; the original failed constraints/CCR are retained in
`soc_synth_r3/map_failed_vname`. The source ADF and RTL did not change.
Only the authoritative `evidence/ACTIVE_PROGRESS.json` records stage qualification.
After successful bitstream gates, `package.py --attempt 2` prepares
`board_package_r2` and runs its file-only precheck. Original r1 is preserved:
its offline AST check caught an inner/outer `except` anchor mismatch before
device access. The generated `npu_async_board_run.py run` uses the
qualified R13 session prefix and a bounded 30-second stream by default. It does
not stop/restart R13; no board run is permitted while that service is preserved.

## Raw And Staged CRC Containment

The first async board failure exposed raw FCS observations with a clean staged
CRC. The physical reason for that divergence remains unproven. Previously only
the staged decision qualified the CDC descriptor. `gmii_fcs_pair_gate` delays
the raw decision by one recovered-clock edge and ANDs it with the staged EOF
decision. A rejected descriptor releases its slot normally and emits no bytes;
CAM0 packet ordering and the existing W0 drain/abort path reject partial frames.
Neither monitor nor frame-integrity protection is disabled.

`fcs_repair.py gate-test --engine modelsim --attempt 7` and
`gate-test --engine verilator --attempt 3` use real CRC monitors, byte/RX_ER
injection, twelve-cycle IFG and real parser/admission/W0/DMA RTL. The small24x1
fixture exercises missing middle packets, bad CRC and subsequent frame recovery;
AXI memory is modeled. `health-test --attempt 3` and `host-test --attempt 3`
cover separate raw observations, actual CDC filtered counts and input SHA metadata.
Use a fresh attempt number when reproducing; prior results remain immutable.

The isolated repair's own SoC synthesis and one Seed5/decon1 physical flow are
required before its package can run. Packet containment is not evidence that
PHY sampling was repaired. Only `ACTIVE_PROGRESS.json` records current physical
and board qualification. That historical instruction authorized a controlled
board window. The latest audit prohibits new board actions and P&R.

## First-Fault Snapshot Semantics

`vision_video_diag` maps `0x918` to the recovered-clock event
`staged_prev && !staged_valid && !staged_packet_good`. The top connects that
decision to the unpaired staged monitor. It counts rejected staged EOFs,
including malformed packets; it is not the CDC filtered counter at `0xa58`.
`0x91c`, `0x920` and `0x924` are raw CRC bad, staged CRC bad and staged malformed.
The real-monitor `diag-test` distinguishes raw-only rejection from staged CRC
and runt rejection through the actual snapshot RTL. Its paired-rejection input
is a local EOF counter for address testing, not a second CDC qualification.

Board r2 stopped at the post-graph health check on `0x918=2` before printing
the later counters. It supplies no OSD acceptance or numerical Graph74 PASS.
The minimal firmware change prints the already held first-fault snapshot before
the existing fatal message. It does not retrigger the snapshot, relax a fault
condition or change model arithmetic. The same routed bitstream is reused for
the already completed diagnostic window; no additional synthesis or P&R is needed.

## Offline System Audit Decision, 2026-11-03

Current scope is offline only. No scan, JTAG, UART, programming, board rerun or
new P&R follows from this audit or the host-only ActiveStore neighbor repair.
Requirements are in `docs/REQUIREMENTS_PHYSICAL_AUDIT_20261103.md`; current
qualification and authorization exist only in `evidence/ACTIVE_PROGRESS.json`.
The original failed files and immutable board packages are unchanged.

### Failure Evidence And Limits

Repair r2 sent nine frames, verified weights and stopped at `0x918=2`, with zero
accepted inference/OSD records. `N74_SOURCE` and `N74_POST` precede the fault;
the frozen firmware therefore reached its post-graph health call, not just the
prestart call. These register accesses do not establish numerical Graph74 PASS.
The missing later fault counters make r2's RX_ER/CRC/malformed category UNKNOWN.

An existing, distinct r5 diagnostic run sent38 frames and recorded four actual
74-op completions/real detection records/OSD ACKs, sources1/8/16/23 and
generations1..4. Their boxes change; no layer CRC was checked. Before the fifth
OSD, the held snapshot reports914=0,918=1,91c=2,920=1,924=0,928=0,a58=2,
a24=51155,a28=0,b0c=37,b10=0,b14=2,b24=0,b2c=0. This establishes a staged CRC
failure category in r5, with no observed RX_ER, malformed, storage or AXI error.
It does not establish PHY/board/FPGA sampling/byte-alignment origin, nor prove
that r2 had the same category. The first raw-only rejection was contained and
the run continued; the later staged CRC failure caused the existing strict stop.

Two CDC-filtered packets per51155 post-good plus2 filtered is about39.1ppm in
this short observation. It is not a PHY bit-error rate, long-run error bound or
count of lost video frames. `frame_bad=330` counts parser bad events, not330
lost frames. Independent counters are39 starts,37 frame_done/clean commits,
two abort ACKs; no partial commit is accepted by these counters.

R5's short interval measured1.30605 inferenceFPS and0.96475s USB-read-to-ACK;
telemetry reports60 raster scans/s and9.5652 input descriptor updates/s. Source
age at ACK is749/820/785/848ms, not target displacement or exposure-to-photon
latency. Nineteen clean commits were skipped by latest-wins between completed
sources. Stability30s, steady-state throughput, physical HDMI motion/tearing
and real DDR deadline/conflict counts remain unqualified. Overall r5 is FAIL.
Existing terminal evidence shows own tasks exited, service closed and byte lock
released; no Flash/SD write or automatic retry occurred.

The one remaining observation proposal is to add existing held `a60/a64` to
the same first-fault UART register list, preserving the original snapshot and
all fault decisions. No new diagnostic state machine, runner or RTL is proposed
for this observation. It has not been built or run by this offline audit.

### PHY Contract

The actual compiled `rc2_video_diag_r1/source/rtl8211f_mdio_init.v` reads clause22
ID registers2/3, but validates only ID1=001c; it never compares ID2's model bits.
The wrapper discards full IDs as `phy_id1_unused/phy_id2_unused`. A found PHY is
therefore not proof of RTL8211F, and current MMIO cannot recover its full ID.

The wrapper overrides RX_DELAY_ENABLE=1. Initialization selects page0xd08,
sets reg0x11 bit8 (TX delay) and reg0x15 bit3 (RX delay), reads them back, issues
BMCR software reset, then reads the actual delay registers again. These writes
assume the F register contract; they are not independent evidence of E/F model
or original straps. `a60` packs state[31:24], selected address[20:16], and flags
error/rx_ok/tx_ok/link/found/done in bits5..0; `a64={delay_tx,delay_rx}`.

The saved parent5652d7ba postmortem has a60=4000001f/a64=01090019: polling state,
address0, no reported MDIO error, link/found/done and expected delay bits match.
That is historical readback under the initializer's assumptions, not r2/r5
readback, full PHY ID, strap measurement or electrical timing signoff. R2/r5
do not contain a60/a64. Manual RTL8211F-CG versus PCB RTL8211E-VB remains open.
Actual PHY marking/full ID and board flight/skew are the precise missing
physical evidence. Keep RX-ID/PCB-skew-dependent input timing CONDITIONAL;
internal STA and115 unchanged unconstrained IO warnings do not close it.

Cross-check source is Linux v6.12 `drivers/net/phy/realtek.c`, saved as
`raw_fcs_repair_r1/realtek_linux_v6.12.c`, SHA0cb29edc739e7eff9323be96e7fc51f5
87ff9c767bbd3992d3f7ff9ba9117d79. It distinguishes exact IDs001cc915(E) and
001cc916(F). E delay control uses page7/extensiona4/reg1c bits13/12/11; F uses
page d08/reg11 bit8 andreg15 bit3. This confirms the model distinction matters;
it supplies no evidence of which chip is physically installed.

### DDR Budget And Deadline

One native request owner is retained until uiFDMA read/write busy both clear.
Round robin has11 possible clients; three video banks provide ownership, not
parallel DDR channels. W0/R0 grants carry80x32B=2560B, split into16-beat AXI
bursts; NPU grants carry at most16 beats. No second master is justified.

One720p BGR0 frame is3,686,400B. Scan60 costs221.184MB/s; input10/30 costs
36.864/110.592MB/s. Historical graph129.006MB plus camera preprocessing1.8432MB
per inference gives403.003MB/s at10video/1.107802inferenceFPS, or476.731MB/s
at30video. The r5 partial1.30605FPS implies428.944MB/s at10video, not a measured
DDR throughput. All figures exclude CPU and protocol/refresh overhead.

CEA720p has22.222us/line and17.239us active time. R0's2048pixel FIFO represents
27.582us active consumption; replenishment is requested below79x8=632 pixels,
about8.512us active slack. A640pixel grant covers8.620us of active video. The
registered/count-crossing request and DDR/AXI stalls reduce available slack;
no saved bound on worst service latency exists. `hdmi_readout` holds its last
pixel when active&&!valid; its local16-bit pixel counter is neither a full-frame
underflow counter nor exposed telemetry. Current diagnostics count accepted
pixels/backpressure, not this underflow event. Thus neither deadline PASS nor
an arbitration deadline miss is proven. Keep arbitration unchanged.

### Face Feasibility, Separate From Video

Offline assets/profile are in `async_video_20261103_r1/face_feasibility_r1`.
Reproduction uses `face_feasibility.py ASSETS connected_graph.json`, Python64
in an isolated WSL venv with ONNX/ONNX Runtime/NumPy. `PROFILE.json` binds assets,
source revision, script SHA, MAC calculation and FP32 pruning smoke; it is an
analysis artifact, not a second progress ledger or INT8/board Golden.
The isolated run used ONNX1.23.2, ONNX Runtime1.31.1 and NumPy2.5.4; no teammate
or board-host Python environment was modified.

Preferred compatibility candidate is the bbox/class subgraph of akanametov's
released YOLOv8n Face checkpoint. Repository revision0037b0bc is frozen. Real
PT SHA d545bf1a..., ONNX06b941fd... are downloaded. Both identify a PoseModel
trained on a local widerface.yaml, names={0:face}, five3D keypoints; the ONNX
has embedded NMS and output[1,300,21]. Filename alone was insufficient. Repo
license is GPL3; ONNX metadata says AGPL3. Checkpoint-specific training manifest,
weight licensing and labelled calibration/validation data are not verified;
the repo's older detect training args are not proof of this pose asset's recipe.

Extracting the six true bbox/class logits removes only keypoint/decode/NMS
branches in an offline copy. ONNX checker passes; all six outputs match the
unpruned FP32 model exactly on one deterministic synthetic input. This is graph
pruning smoke, not face quality or independent integer Golden. The subgraph has
63 conv +6 Add +3 MaxPool +2 Resize, matching Graph74's operation-family counts;
45 backbone conv shape signatures match. Connectivity/quantization/packing
compatibility is still unproven. Each head has64 box logits and1 face logit;
classification hidden width is64 rather than current80. Regenerate descriptors,
quant parameters, packed weights and class-count/stride/position post interface;
do not alter current COCO80 or count padded class lanes as real categories.

Preprocessing source v8.3.241 is frozen: BGR->RGB,NCHW,float/255,centered
LetterBox114 with OpenCV linear resize. The current RGB565 truncation, integer
normalization and hardware resize must be reconciled and independently checked;
they are not automatically this checkpoint's calibrated input contract.

Actual dense conv MAC at640 is4.040832GMAC (full pose4.1659584). At256 the same
spatial topology estimates0.646533GMAC, roughly7.49FPS at historical effective
4.842708GMAC/s, before changing overhead/tiling/quantization costs. At320 it is
1.010208GMAC,4.79FPS. Only256 among320/256/224/192 preserves all existing TILE4
spatial divisibility. Smaller sizes here are estimates, not qualified exports;
resolution/accuracy and10FPS remain unresolved. 10FPS budget is0.484271GMAC.

UltraFace RFB320 ONNX was also measured:240x320,0.100419GMAC, MIT code license,
18 grouped/depthwise convolutions and dilation2/3/5, SSD priors/Softmax decode.
Dense diagonal lowering already costs0.752381GMAC before padding/dilation;
this would change both compute support and the required DFL interface. Do not
select it as a drop-in weight migration. Prioritize the YOLO Face256 compatibility
and INT8/labelled-accuracy study; keep10FPS as an unmet target, not a lowered
acceptance claim. No Face model or post arithmetic has been deployed.

### Separate CPU Qualification

Official CPU scores require CoreMark/MHz, maximum clock and CoreMark/LUT with
at least10s execution. This is distinct from the project's Face10FPS/200ms
suggested target. Standalone CPU175 scores do not qualify integrated CPU125/
NPU50. Same-bitstream integrated CoreMark and Face quality/performance are still
NOT_MEASURED; this audit performs no board benchmark.
