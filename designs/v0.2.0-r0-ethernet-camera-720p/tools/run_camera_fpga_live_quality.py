#!/usr/bin/env python3
"""One-command B044 live camera -> FPGA R0 -> PC mirror demo.

The camera is opened once, manual exposure is calibrated during startup, and
the selected exposure is then held. The sender uses the validated native
Winsock v2 pacing. The receiver keeps only bounded in-memory frame assembly;
it does not save a frame per video frame.
"""
from __future__ import annotations

import argparse
import datetime as dt
import subprocess
import sys
import time
from pathlib import Path

from board_link_preflight import require_board_link
from run_camera_fpga_display import terminate_process
from storage_budget import require_online_budget

ROOT = Path(__file__).resolve().parents[1]
PYTHON = sys.executable
SENDER = ROOT / 'tools' / 'pc_camera_native_winsock.py'
NATIVE = ROOT / 'tools' / 'native_winsock_wirepaced_v2_sender.exe'
RECEIVER = ROOT / 'tools' / 'fpga_video_receiver_a092.py'


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--camera', type=int, default=0)
    ap.add_argument('--width', type=int, default=1280)
    ap.add_argument('--height', type=int, default=720)
    ap.add_argument('--fps', type=float, default=30.0)
    ap.add_argument('--exposure', type=float, default=-6.0)
    ap.add_argument('--gain', type=float, default=0.0)
    ap.add_argument('--no-calibrate-exposure', action='store_true')
    ap.add_argument('--denoise', choices=('none', 'mild'), default='mild')
    ap.add_argument('--duration', type=float, default=0.0,
                    help='seconds; 0 means until Esc/q/Ctrl-C')
    ap.add_argument('--log-dir', type=Path, default=None)
    args = ap.parse_args()
    if min(args.width, args.height) <= 0 or args.fps <= 0 or args.duration < 0:
        ap.error('geometry/fps/duration must be valid')
    if not NATIVE.is_file():
        ap.error(f'validated native sender not found: {NATIVE}')

    try:
        require_board_link()
        # The full implementation workspace has a persistent storage
        # checkpoint. A copied Git release is intentionally smaller and does
        # not carry the private historical checkpoint; retain the same bounded
        # RAM policy there while skipping a workspace-specific disk scan.
        checkpoint = ROOT / 'log' / 'storage_guard_baseline.json'
        if checkpoint.is_file():
            budget = require_online_budget(
                max(1, int(args.fps * 60)), 30, reference_frames=1,
                assembly_frames=4, verification_frames=1,
                receiver_buffer_bytes=64 * 1024 * 1024)
        else:
            budget = {
                'mode': 'packaged-release-bounded',
                'receiver_buffer_bytes': 64 * 1024 * 1024,
                'assembly_frames': 8,
                'all_frame_files_saved': False,
            }
    except (RuntimeError, ValueError) as exc:
        ap.error(str(exc))

    stamp = dt.datetime.now().strftime('%Y%m%d_%H%M%S')
    log_dir = (args.log_dir or ROOT / 'log' / f'camera_fpga_live_quality_{stamp}').resolve()
    log_dir.mkdir(parents=True, exist_ok=False)
    camera_status = log_dir / 'camera_status.json'
    diagnostic_dir = log_dir / 'camera_startup'
    receiver_status = log_dir / 'receiver_status.json'
    sender_log_path = log_dir / 'sender.log'
    receiver_log_path = log_dir / 'receiver.log'

    sender_cmd = [
        PYTHON, '-u', str(SENDER), '--native-exe', str(NATIVE),
        '--camera', str(args.camera), '--width', str(args.width),
        '--height', str(args.height), '--fps', str(args.fps),
        '--camera-exposure', str(args.exposure), '--camera-gain', str(args.gain),
        '--target-ip', '169.254.82.2', '--target-port', '5000',
        '--bind-ip', '169.254.82.148', '--payload-size', '1400',
        '--send-buffer-bytes', '262144', '--segment-batch', '0',
        '--packet-period-us', '20', '--frame-idle-us', '0',
        '--wait-mode', 'high-res', '--native-priority', 'above-normal',
        '--live-quality', '--denoise', args.denoise,
        '--camera-status', str(camera_status), '--diagnostic-dir', str(diagnostic_dir),
        '--frames', '0',
    ]
    if not args.no_calibrate_exposure:
        sender_cmd.append('--calibrate-exposure')
    receiver_cmd = [
        PYTHON, '-u', str(RECEIVER), '--bind-ip', '169.254.82.148',
        '--port', '5001', '--timeout', '2', '--status-json', str(receiver_status),
    ]
    print(f'LIVE_CAMERA_FPGA log_dir={log_dir}', flush=True)
    print(f'bounded_preflight={budget}', flush=True)
    print('The window is "FPGA HDMI mirror". Press Esc or q to stop.', flush=True)

    receiver = sender = None
    started = time.monotonic()
    normal_stop = False
    creationflags = getattr(subprocess, 'CREATE_NO_WINDOW', 0)
    try:
        with receiver_log_path.open('w', encoding='utf-8') as rxlog, \
                sender_log_path.open('w', encoding='utf-8') as txlog:
            receiver = subprocess.Popen(receiver_cmd, cwd=str(ROOT), stdout=rxlog,
                                        stderr=subprocess.STDOUT,
                                        creationflags=creationflags)
            time.sleep(1.0)
            sender = subprocess.Popen(sender_cmd, cwd=str(ROOT), stdout=txlog,
                                      stderr=subprocess.STDOUT,
                                      creationflags=creationflags)
            while True:
                if receiver.poll() is not None:
                    normal_stop = receiver.returncode == 0
                    print(f'receiver exited rc={receiver.returncode}', flush=True)
                    break
                if sender.poll() is not None:
                    print(f'sender exited rc={sender.returncode}', flush=True)
                    break
                if args.duration and time.monotonic() - started >= args.duration:
                    normal_stop = True
                    print('duration reached', flush=True)
                    break
                time.sleep(0.2)
    except KeyboardInterrupt:
        normal_stop = True
        print('Ctrl-C received', flush=True)
    finally:
        terminate_process(sender, 'sender')
        terminate_process(receiver, 'receiver')
    sender_rc = None if sender is None else sender.returncode
    receiver_rc = None if receiver is None else receiver.returncode
    print(f'DONE sender_rc={sender_rc} receiver_rc={receiver_rc}', flush=True)
    print(f'camera_status={camera_status}', flush=True)
    print(f'receiver_status={receiver_status}', flush=True)
    print(f'logs={log_dir}', flush=True)
    return 0 if normal_stop or (sender_rc == 0 and receiver_rc == 0) else 1


if __name__ == '__main__':
    raise SystemExit(main())
