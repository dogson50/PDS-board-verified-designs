#!/usr/bin/env python3
"""Run the complete PC-camera <-> FPGA video loop.

The sender and receiver deliberately run as separate processes.  A 1280x720
RGB565 frame is a large UDP burst; keeping the receiver in its own process
prevents OpenCV/frame reconstruction work from starving the camera sender.

The receiver window is the R0 accepted-stream mirror, i.e. the same stream
that is read for HDMI.  It is not a direct capture of the physical HDMI
connector, but it is the useful remote view when the board is unattended.
"""
from __future__ import annotations

import argparse
import datetime as dt
import os
from pathlib import Path
import signal
import subprocess
import sys
import time
from board_link_preflight import require_board_link


ROOT = Path(__file__).resolve().parents[1]
NATIVE_CAMERA_SENDER = ROOT / "tools" / "pc_camera_native_winsock.py"
LEGACY_SENDER = ROOT / "tools" / "pc_video_sender_a092.py"
RECEIVER = ROOT / "tools" / "fpga_video_receiver_a092.py"


def terminate_process(proc: subprocess.Popen[object] | None, name: str) -> None:
    if proc is None or proc.poll() is not None:
        return
    print(f"stopping {name} pid={proc.pid}", flush=True)
    # The production sender is a Python capture bridge with a native
    # Winsock child.  Terminating only the bridge leaves that child alive on
    # Windows, which can keep the camera or UDP port occupied.  taskkill /T
    # targets this exact process tree and does not touch unrelated jobs.
    if os.name == "nt":
        try:
            subprocess.run(
                ["taskkill", "/PID", str(proc.pid), "/T", "/F"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                check=False,
            )
            proc.wait(timeout=4)
            return
        except (OSError, subprocess.TimeoutExpired):
            pass
    proc.terminate()
    try:
        proc.wait(timeout=4)
    except subprocess.TimeoutExpired:
        print(f"killing {name} pid={proc.pid}", flush=True)
        proc.kill()
        proc.wait(timeout=4)


def main() -> int:
    ap = argparse.ArgumentParser(
        description="Open the PC camera, send RGB565 to FPGA, and display the returned R0 video."
    )
    ap.add_argument("--target-ip", default="169.254.82.2",
                    help="FPGA ingress IPv4 address")
    ap.add_argument("--bind-ip", default="169.254.82.148",
                    help="PC Ethernet IPv4 address")
    ap.add_argument("--target-port", type=int, default=5000)
    ap.add_argument("--receiver-port", type=int, default=5001)
    ap.add_argument("--camera", type=int, default=0)
    ap.add_argument("--width", type=int, default=1280)
    ap.add_argument("--height", type=int, default=720)
    ap.add_argument("--fps", type=float, default=30.0)
    ap.add_argument("--payload-size", type=int, default=1400)
    ap.add_argument("--send-buffer-bytes", type=int, default=2097152)
    ap.add_argument("--segment-batch",type=int,choices=range(1,33),default=32,
                    help="native Winsock segmentation batch, same32 as the board validation")
    ap.add_argument("--packet-gap-us", type=float, default=0.0,
                    help="optional microsecond pacing; native sender default is 0")
    ap.add_argument("--camera-exposure", type=float, default=-6.0)
    ap.add_argument("--camera-gain", type=float, default=0.0)
    ap.add_argument("--camera-gamma", type=float, default=None)
    ap.add_argument("--duration", type=float, default=0.0,
                    help="seconds to run; 0 means until Esc/Ctrl-C")
    ap.add_argument("--log-dir", type=Path, default=None,
                    help="where sender/receiver logs and latest.png are saved")
    ap.add_argument("--save-all", action="store_true",
                    help="save every returned frame as PNG; slower, off by default")
    ap.add_argument("--save-latest", action="store_true",
                    help="save latest returned frame as PNG once per second; off for maximum receive stability")
    ap.add_argument("--no-window", action="store_true",
                    help="receive and save video without opening the display window")
    ap.add_argument("--legacy-python-sender", action="store_true",
                    help="use the old Python per-datagram sender for comparison only")
    transport = ap.add_mutually_exclusive_group()
    transport.add_argument("--connected", dest="connected", action="store_true",
                           default=True, help="use one connected UDP socket (default)")
    transport.add_argument("--unconnected", dest="connected", action="store_false",
                           help="use sendto() for every UDP packet")
    ap.add_argument("--broadcast", action="store_true",
                    help="enable IPv4 broadcast on the sender socket")
    args = ap.parse_args()

    if args.width <= 0 or args.height <= 0 or args.fps <= 0:
        ap.error("width, height and fps must be positive")
    if args.payload_size < 256 or args.payload_size > 1400 or args.payload_size % 2:
        ap.error("payload-size must be even and between 256 and 1400")
    if args.duration < 0:
        ap.error("duration must be non-negative")
    if args.broadcast and not args.legacy_python_sender:
        ap.error("native camera bridge does not support broadcast; no silent transport fallback")
    if args.target_ip == "169.254.82.2" and not args.broadcast:
        if args.bind_ip != "169.254.82.148":
            ap.error("fixed board link requires bind-ip169.254.82.148")
        try:
            require_board_link()
        except RuntimeError as exc:
            ap.error(str(exc))

    stamp = dt.datetime.now().strftime("%Y%m%d_%H%M%S")
    log_dir = args.log_dir or (ROOT / "log" / f"camera_fpga_display_{stamp}")
    log_dir.mkdir(parents=True, exist_ok=True)
    returned_dir = log_dir / "returned_frames"
    returned_dir.mkdir(parents=True, exist_ok=True)

    sender_log_path = log_dir / "sender.log"
    receiver_log_path = log_dir / "receiver.log"
    latest_image = log_dir / "latest.png"
    status_json = log_dir / "receiver_status.json"

    if args.legacy_python_sender:
        sender_cmd = [
            sys.executable, str(LEGACY_SENDER),
            "--source", "camera",
            "--camera", str(args.camera),
            "--camera-exposure", str(args.camera_exposure),
            "--camera-gain", str(args.camera_gain),
            "--target-ip", args.target_ip,
            "--target-port", str(args.target_port),
            "--bind-ip", args.bind_ip,
            "--width", str(args.width),
            "--height", str(args.height),
            "--fps", str(args.fps),
            "--payload-size", str(args.payload_size),
            "--send-buffer-bytes", str(args.send_buffer_bytes),
            "--packet-gap-us", str(args.packet_gap_us),
        ]
        if args.camera_gamma is not None:
            sender_cmd += ["--camera-gamma", str(args.camera_gamma)]
        if args.connected:
            sender_cmd.append("--connected")
        if args.broadcast:
            sender_cmd.append("--broadcast")
    else:
        sender_cmd = [
            sys.executable, str(NATIVE_CAMERA_SENDER),
            "--camera", str(args.camera),
            "--camera-exposure", str(args.camera_exposure),
            "--camera-gain", str(args.camera_gain),
            "--target-ip", args.target_ip,
            "--target-port", str(args.target_port),
            "--bind-ip", args.bind_ip,
            "--width", str(args.width),
            "--height", str(args.height),
            "--fps", str(args.fps),
            "--payload-size", str(args.payload_size),
            "--send-buffer-bytes", str(args.send_buffer_bytes),
            "--packet-gap-us", str(args.packet_gap_us),
            "--segment-batch", str(args.segment_batch),
            "--wait-mode", "high-res",
            "--native-priority", "above-normal",
        ]
        if args.camera_gamma is not None:
            sender_cmd += ["--camera-gamma", str(args.camera_gamma)]

    receiver_cmd = [
        sys.executable, str(RECEIVER),
        "--bind-ip", args.bind_ip,
        "--port", str(args.receiver_port),
        "--status-json", str(status_json),
        "--timeout", "2",
    ]
    if args.save_latest:
        receiver_cmd += ["--latest-image", str(latest_image)]
    if args.save_all:
        receiver_cmd += ["--save-dir", str(returned_dir)]
    if args.no_window:
        receiver_cmd.append("--no-window")

    creationflags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    sender = receiver = None
    normal_stop = False
    started = time.monotonic()
    print(f"CAMERA_FPGA_DISPLAY log_dir={log_dir}", flush=True)
    print(f"sender:   {' '.join(sender_cmd)}", flush=True)
    print(f"receiver: {' '.join(receiver_cmd)}", flush=True)
    print("Press Esc in the FPGA mirror window or Ctrl-C to stop.", flush=True)

    try:
        # Start the receiver first so the first returned frame is not lost.
        with receiver_log_path.open("w", encoding="utf-8") as receiver_log, \
                sender_log_path.open("w", encoding="utf-8") as sender_log:
            receiver = subprocess.Popen(
                receiver_cmd, cwd=str(ROOT), stdout=receiver_log,
                stderr=subprocess.STDOUT, creationflags=creationflags,
            )
            time.sleep(1.0)
            sender = subprocess.Popen(
                sender_cmd, cwd=str(ROOT), stdout=sender_log,
                stderr=subprocess.STDOUT, creationflags=creationflags,
            )

            while True:
                if receiver.poll() is not None:
                    print(f"receiver exited rc={receiver.returncode}", flush=True)
                    normal_stop = receiver.returncode == 0
                    break
                if sender.poll() is not None:
                    print(f"sender exited rc={sender.returncode}", flush=True)
                    break
                if args.duration and time.monotonic() - started >= args.duration:
                    print("duration reached", flush=True)
                    normal_stop = True
                    break
                time.sleep(0.2)
    except KeyboardInterrupt:
        print("Ctrl-C received", flush=True)
        normal_stop = True
    finally:
        terminate_process(sender, "sender")
        terminate_process(receiver, "receiver")

    sender_rc = None if sender is None else sender.returncode
    receiver_rc = None if receiver is None else receiver.returncode
    print(f"DONE sender_rc={sender_rc} receiver_rc={receiver_rc}", flush=True)
    print(f"latest_image={latest_image}", flush=True)
    print(f"status_json={status_json}", flush=True)
    print(f"logs={log_dir}", flush=True)
    return 0 if normal_stop else (0 if sender_rc == 0 and receiver_rc == 0 else 1)


if __name__ == "__main__":
    raise SystemExit(main())
