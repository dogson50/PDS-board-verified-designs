#!/usr/bin/env python3
"""Camera capture bridge for the native Winsock CAM0 sender.

OpenCV is used only for camera acquisition and RGB565 conversion. Frames are
handed to the native sender through a two-slot Windows named shared-memory
ring; Python never constructs or sends UDP packets.
"""
from __future__ import annotations

import argparse
import ctypes
from ctypes import wintypes
import hashlib
import json
import math
import mmap
import os
import subprocess
import time
from pathlib import Path

from pc_video_sender_a092 import VideoSource
from board_link_preflight import require_board_link


ROOT = Path(__file__).resolve().parents[1]
NATIVE = ROOT / "tools" / "native_winsock_segmented_sender.exe"
WAIT_OBJECT_0 = 0
WAIT_TIMEOUT = 0x102
WAIT_FAILED = 0xFFFFFFFF
SYNCHRONIZE = 0x00100000
EVENT_MODIFY_STATE = 0x0002


class SharedFrameRing:
    """Two-slot mmap plus auto-reset Win32 events shared with the native sender."""

    def __init__(self, name: str, frame_bytes: int) -> None:
        if os.name != "nt":
            raise RuntimeError("the native camera bridge requires Windows")
        self.name = name
        self.frame_bytes = frame_bytes
        self.mm = mmap.mmap(-1, frame_bytes * 2, tagname=name, access=mmap.ACCESS_WRITE)
        self.k32 = ctypes.WinDLL("kernel32", use_last_error=True)
        self.k32.OpenEventW.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.LPCWSTR]
        self.k32.OpenEventW.restype = wintypes.HANDLE
        self.k32.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
        self.k32.WaitForSingleObject.restype = wintypes.DWORD
        self.k32.WaitForMultipleObjects.argtypes = [
            wintypes.DWORD, ctypes.POINTER(wintypes.HANDLE), wintypes.BOOL, wintypes.DWORD,
        ]
        self.k32.WaitForMultipleObjects.restype = wintypes.DWORD
        self.k32.SetEvent.argtypes = [wintypes.HANDLE]
        self.k32.SetEvent.restype = wintypes.BOOL
        self.k32.CloseHandle.argtypes = [wintypes.HANDLE]
        self.k32.CloseHandle.restype = wintypes.BOOL
        self.ready = []
        self.done = []
        self.peer = None

    def _check_peer(self) -> None:
        if self.peer is None:
            raise RuntimeError("shared ring requires its owned native sender process")
        rc = self.peer.poll()
        if rc is not None:
            raise RuntimeError(f"native sender exited while waiting for shared ring rc={rc}")

    def open_events(self, peer: subprocess.Popen, timeout: float = 10.0) -> None:
        if not math.isfinite(timeout) or timeout <= 0:
            raise ValueError("event startup timeout must be finite and positive")
        self.peer = peer  # Keep the Popen process handle alive throughout each wait.
        deadline = time.monotonic() + timeout
        while True:
            self._check_peer()
            handles = []
            try:
                for kind in ("ready", "done"):
                    for slot in range(2):
                        h = self.k32.OpenEventW(
                            SYNCHRONIZE | EVENT_MODIFY_STATE,
                            False,
                            f"{self.name}.{kind}.{slot}",
                        )
                        if not h:
                            raise FileNotFoundError(ctypes.get_last_error(), kind, slot)
                        handles.append(h)
                self.ready = handles[0:2]
                self.done = handles[2:4]
                return
            except FileNotFoundError:
                for h in handles:
                    self.k32.CloseHandle(h)
                if time.monotonic() >= deadline:
                    raise TimeoutError("native sender shared-memory events did not appear")
                time.sleep(0.01)

    def write_frame(self, slot: int, raw: bytes, *, timeout: float = 10.0) -> None:
        if slot not in (0, 1) or len(raw) != self.frame_bytes:
            raise ValueError("shared slot must be 0/1 and contain exactly one RGB565 frame")
        if not math.isfinite(timeout) or timeout <= 0:
            raise ValueError("shared slot timeout must be finite and positive")
        self._check_peer()
        # A pre-write poll alone races with native exit during camera.read().
        # Wait for either child exit (index0, priority if both signal) or slot
        # ownership. Small bounded slices also allow Ctrl-C; no busy spin, no
        # silent frame overwrite/drop/restart and no change to native UDP pacing.
        # https://learn.microsoft.com/en-us/windows/win32/api/synchapi/nf-synchapi-waitformultipleobjects
        handles = (wintypes.HANDLE * 2)(int(self.peer._handle), self.done[slot])
        deadline = time.monotonic() + timeout
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError(f"native sender stalled; shared slot {slot} not released within {timeout:g}s")
            result = self.k32.WaitForMultipleObjects(2, handles, False, min(100, max(1, math.ceil(remaining * 1000))))
            if result == WAIT_OBJECT_0:
                self._check_peer()
                raise RuntimeError("native process handle signaled without an exit status")
            if result == WAIT_OBJECT_0 + 1:
                break
            if result == WAIT_TIMEOUT:
                continue
            if result == WAIT_FAILED:
                raise ctypes.WinError(ctypes.get_last_error())
            raise RuntimeError(f"waiting for shared slot {slot} failed: {result}")
        self._check_peer()
        self.mm.seek(slot * self.frame_bytes)
        self.mm.write(raw)
        if not self.k32.SetEvent(self.ready[slot]):
            raise ctypes.WinError(ctypes.get_last_error())

    def close(self) -> None:
        for h in self.ready + self.done:
            if h:
                self.k32.CloseHandle(h)
        self.ready = []
        self.done = []
        self.mm.close()


def main() -> int:
    ap = argparse.ArgumentParser(description="Capture a PC camera and feed native Winsock CAM0 sender")
    ap.add_argument("--native-exe", type=Path, default=NATIVE)
    ap.add_argument("--camera", type=int, default=0)
    ap.add_argument("--width", type=int, default=1280)
    ap.add_argument("--height", type=int, default=720)
    ap.add_argument("--fps", type=float, default=30.0)
    ap.add_argument("--target-ip", default="169.254.82.2")
    ap.add_argument("--target-port", type=int, default=5000)
    ap.add_argument("--bind-ip", default="169.254.82.148")
    ap.add_argument("--payload-size", type=int, default=1400)
    ap.add_argument("--send-buffer-bytes", type=int, default=2097152)
    ap.add_argument("--segment-batch",type=int,choices=range(0,33),default=32,
                    help="native UDP_SEND_MSG_SIZE batch;0 explicitly selects legacy per-datagram sending")
    ap.add_argument("--packet-gap-us", type=float, default=0.0,
                    help="optional microsecond pacing between UDP datagrams; 0 is the native 30-fps default")
    ap.add_argument("--packet-period-us",type=float,default=0.0,
                    help="opt-in native datagram start-to-start budget; experimental sender required")
    ap.add_argument("--frame-idle-us", type=float, default=0.0,
                    help="optional native minimum inter-frame send-call idle, not a wire timestamp")
    ap.add_argument("--frame-timing-log", type=Path, default=None)
    ap.add_argument("--timer-period-ms", type=int, choices=[0, 1], default=0)
    ap.add_argument("--wait-mode", choices=["legacy", "high-res"], default="high-res")
    ap.add_argument("--native-priority", choices=["unchanged", "above-normal"], default="above-normal",
                    help="opt-in scheduling control for this owned native child only")
    ap.add_argument("--camera-exposure", type=float, default=-6.0)
    ap.add_argument("--camera-gain", type=float, default=0.0)
    ap.add_argument("--camera-gamma", type=float, default=None)
    ap.add_argument("--frames", type=int, default=0, help="0 means until Ctrl-C")
    ap.add_argument("--debug-timing", action="store_true")
    ap.add_argument("--live-quality", action="store_true", help="startup exposure calibration and bounded spatial denoise")
    ap.add_argument("--calibrate-exposure", action="store_true")
    ap.add_argument("--denoise", choices=['none', 'mild'], default='mild')
    ap.add_argument("--camera-status", type=Path, default=None)
    ap.add_argument("--diagnostic-dir", type=Path, default=None, help="save only two startup images")
    args = ap.parse_args()
    if args.frames < 0 or args.fps <= 0 or args.width <= 0 or args.height <= 0:
        ap.error("frames must be non-negative and geometry/fps must be positive")
    if not args.native_exe.is_file():
        ap.error(f"native sender not found: {args.native_exe}")
    if args.target_ip == "169.254.82.2":
        if args.bind_ip != "169.254.82.148":ap.error("fixed board link requires bind-ip169.254.82.148")
        try:require_board_link()
        except RuntimeError as exc:ap.error(str(exc))
    meta_path=Path(str(args.native_exe)+'.build.json')
    if not meta_path.is_file():ap.error("native sender compilation provenance missing")
    meta=json.loads(meta_path.read_text(encoding='utf-8-sig'))
    digest=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
    # Older build manifests did not record compiler_rc.  The executable and
    # source hashes remain the authoritative provenance checks in that case;
    # when the field is present, still require a successful compiler result.
    if (('compiler_rc' in meta and meta.get('compiler_rc')!=0)
            or digest(args.native_exe)!=meta.get('executable_sha256')
            or digest(Path(meta['source']))!=meta.get('source_sha256_after')):
        ap.error("native sender executable/source compilation hashes do not match")
    if args.segment_batch and 'UDP_SEND_MSG_SIZE' not in Path(meta['source']).read_text(encoding='utf-8'):
        ap.error("selected native sender has no segmentation support; use --segment-batch 0 only for explicit legacy comparison")

    frame_bytes = args.width * args.height * 2
    shared_name = f"PDS_CAM0_{os.getpid()}_{time.time_ns()}"
    ring = SharedFrameRing(shared_name, frame_bytes)
    native_cmd = [
        str(args.native_exe), "--shared-memory-rgb565", "--shared-name", shared_name,
        "--target-ip", args.target_ip, "--target-port", str(args.target_port),
        "--bind-ip", args.bind_ip, "--width", str(args.width),
        "--height", str(args.height), "--fps", str(args.fps),
        "--payload-size", str(args.payload_size), "--frames", str(args.frames),
        "--send-buffer-bytes", str(args.send_buffer_bytes),
        "--packet-gap-us", str(args.packet_gap_us),
    ]
    if args.frame_idle_us or args.frame_timing_log:
        native_cmd += ["--frame-idle-us", str(args.frame_idle_us)]
    if args.frame_timing_log:
        native_cmd += ["--frame-timing-log", str(args.frame_timing_log.resolve())]
    if args.timer_period_ms:
        native_cmd += ["--timer-period-ms", str(args.timer_period_ms)]
    if args.wait_mode != "legacy":
        native_cmd += ["--wait-mode", args.wait_mode]
    if args.packet_period_us:native_cmd += ["--packet-period-us",str(args.packet_period_us)]
    if args.segment_batch:native_cmd += ["--segment-batch",str(args.segment_batch)]
    if args.debug_timing:
        native_cmd.append("--debug-timing")
    print("CAMERA_NATIVE_CAPTURE native=" + " ".join(native_cmd), flush=True)
    native = None
    source = None
    sent_frames = 0
    user_stop = False
    started = None
    capture_finished = None
    first_frame_handed = None
    try:
        # Open/configure the camera before starting the sender stopwatch.  A
        # DirectShow device can spend several seconds negotiating its first
        # frame; counting that setup time as transport FPS made a healthy
        # 30-fps stream look like 10-12 fps in the old wrapper.
        if args.live_quality:
            from live_camera_source import LiveCameraSource
            source = LiveCameraSource(args.camera, args.width, args.height, args.fps,
                                      args.camera_exposure, args.camera_gain,
                                      args.calibrate_exposure, args.denoise,
                                      args.camera_status, args.diagnostic_dir)
        else:
            source = VideoSource(
                "camera", args.camera, args.width, args.height,
                exposure=args.camera_exposure, gain=args.camera_gain,
                gamma=args.camera_gamma, fps=args.fps,
            )
        native = subprocess.Popen(native_cmd, cwd=str(ROOT))
        k32 = ctypes.WinDLL("kernel32", use_last_error=True)
        k32.SetPriorityClass.argtypes = [wintypes.HANDLE, wintypes.DWORD]
        k32.SetPriorityClass.restype = wintypes.BOOL
        k32.GetPriorityClass.argtypes = [wintypes.HANDLE]
        k32.GetPriorityClass.restype = wintypes.DWORD
        before_priority = k32.GetPriorityClass(int(native._handle))
        if not before_priority:
            raise ctypes.WinError(ctypes.get_last_error())
        if args.native_priority == "above-normal":
            if not k32.SetPriorityClass(int(native._handle), 0x8000):
                raise ctypes.WinError(ctypes.get_last_error())
        after_priority = k32.GetPriorityClass(int(native._handle))
        if not after_priority or (args.native_priority == "above-normal" and after_priority != 0x8000):
            raise RuntimeError("native priority request not effective")
        print(f"CAMERA_NATIVE_PRIORITY request={args.native_priority} before=0x{before_priority:X} after=0x{after_priority:X}", flush=True)
        ring.open_events(native)
        started = time.monotonic()
        while args.frames == 0 or sent_frames < args.frames:
            if native.poll() is not None:
                raise RuntimeError(f"native sender exited rc={native.returncode}")
            read_started = time.perf_counter()
            raw, _image = source.read()
            read_done = time.perf_counter()
            ring.write_frame(sent_frames & 1, raw)
            write_done = time.perf_counter()
            sent_frames += 1
            if args.live_quality:
                source.report(sent_frames, (write_done-read_done)*1000)
            if first_frame_handed is None:
                first_frame_handed = time.monotonic()
            if args.debug_timing and (sent_frames <= 3 or sent_frames % 10 == 0):
                print(f"CAMERA_NATIVE_TIMING frame={sent_frames} read_ms={(read_done-read_started)*1000:.2f} handoff_ms={(write_done-read_done)*1000:.2f}", flush=True)
            if sent_frames == 1 or sent_frames % 30 == 0:
                elapsed = max(time.monotonic() - started, 1e-9)
                print(f"CAMERA_NATIVE_FRAME frames={sent_frames} input_fps={sent_frames / elapsed:.3f}", flush=True)
    except KeyboardInterrupt:
        user_stop = True
        print("CAMERA_NATIVE_CAPTURE Ctrl-C", flush=True)
    finally:
        capture_finished = time.monotonic()
        if source is not None:
            source.close()
        if native is not None:
            try:
                if native.poll() is None:
                    if args.frames > 0 and sent_frames == args.frames and not user_stop:
                        # Publishing the final slot is not completion of its
                        # UDP send. Allow a healthy finite sender to drain it.
                        native.wait(timeout=10)
                    else:
                        # Mid-capture failure/stop cannot leave AcquireFrame
                        # blocked forever on an event with no producer.
                        native.terminate()
                native.wait(timeout=10)
            except subprocess.TimeoutExpired:
                native.kill()
                native.wait(timeout=5)
        ring.close()
    elapsed = max(capture_finished - started, 1e-9) if started is not None and capture_finished is not None else 0.0
    native_rc = None if native is None else native.returncode
    input_fps = sent_frames / elapsed if elapsed > 0 else 0.0
    steady_elapsed = (capture_finished - first_frame_handed) if capture_finished is not None and first_frame_handed is not None else 0.0
    steady_fps = ((sent_frames - 1) / steady_elapsed) if sent_frames > 1 and steady_elapsed > 0 else 0.0
    print(f"CAMERA_NATIVE_DONE frames={sent_frames} input_fps={input_fps:.3f} steady_input_fps={steady_fps:.3f} native_rc={native_rc}", flush=True)
    return 0 if user_stop or native_rc == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
