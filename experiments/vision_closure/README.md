# Native Vision SoC closure

Isolated CDC/timing and real CPU integration work based on `d3a2b9f`.
Original routed ADF and immutable native snapshots remain unchanged.
External artifacts: `A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1`.

Qualification is recorded separately for original Route, constraint-only
re-STA, modified RTL tests, CPU firmware execution and any new implementation.
No board access, seed sweep or repeated full SD model load.

Validated entry points (run from the repository root):

```powershell
py -3 -X utf8 experiments/vision_closure/run.py verify
py -3 -X utf8 experiments/vision_closure/native_rearm.py collect
py -3 -X utf8 experiments/vision_closure/postroute_audit.py collect
py -3 -X utf8 experiments/vision_closure/dynamic_frames.py collect
wsl -d Ubuntu-A -- python3 /mnt/a/PDS-D750-175-camera-touch/experiments/vision_closure/cleanup.py --verify-only
```

The collectors verify existing artifacts; they do not repeat Full74 or EDA.
`native_rearm.py` also contains the isolated prepare/build/execute steps;
the two identical input frames are SIM_ONLY and not the routed IRQ design.
`pin_repair.py` preserves the failed SCF attempt and restores the four
historical board TX pads through a new FDC compile/implementation snapshot.
Its new physical results must not inherit the previous optimized STA result.

`pin_repair.py sta --collect-only` audits the completed new timing report
without launching PDS. It preserves the initial strict collection rejection
of stale synthesis aliases and checks the corrected Slow/Fast FIFO, Gray,
IRQ, pulse-width and skew coverage. The 47/112 missing IO delays remain
signoff blockers. The repaired Route does not include the rearm prototype.

`dynamic_frames.py` incrementally links the qualified rearm RTL archive.
The prepared original/zero input run is bounded to 1350 seconds. Only the
original input has independent numeric Golden; the zero frame must change
the actual CPU detection records while retaining all protocol checks.
The completed run passed in 978.390 seconds: 148 operations/126 convolutions,
CPU detections 4 -> 0, IRQ/EOI 148 and AW/B 238298/238298. `collect` verifies
the preserved log, actual record words, RTL/firmware and frozen workload
hashes without repeating simulation. No active heavy task remains.
