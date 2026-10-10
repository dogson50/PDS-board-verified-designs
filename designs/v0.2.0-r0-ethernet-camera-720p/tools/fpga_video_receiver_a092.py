#!/usr/bin/env python3
"""Receive the FPGA HDMI-frame mirror (VID0/RGB565) over UDP.

The FPGA sends one UDP datagram per packet on port 5001.  Frames are rebuilt
from packet_id, checked for completeness, converted to BGR and displayed by
OpenCV.  This is a remote preview of the committed DDR/HDMI frame; it is
30fps source mirror is independent of the physical 720p60 HDMI scanout.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import socket
import struct
import time
from dataclasses import dataclass
from pathlib import Path

try:
    import cv2
except ImportError:
    cv2 = None
import numpy as np
from video_packet_assembler import VideoPacketAssembler

MAGIC = b"VID0"
PIXEL_FORMAT_RGB565_BE = 1
HEADER = struct.Struct(">4sIHHHHBBH")


def poll_window_events(cv, now: float, next_poll: float) -> tuple[bool, float]:
    if now < next_poll:
        return True, next_poll
    poll = getattr(cv, "pollKey", None)
    key = poll() if callable(poll) else cv.waitKey(1)
    visible = cv.getWindowProperty("FPGA HDMI mirror", cv.WND_PROP_VISIBLE)
    return key & 0xFF not in (27, ord("q")) and visible >= 1, now + 1.0 / 60.0

def rgb565_be_to_bgr(raw: bytes, width: int, height: int) -> np.ndarray:
    px = np.frombuffer(raw, dtype=">u2").astype(np.uint16)
    px = px.reshape((height, width))
    r = ((px >> 11) & 0x1F).astype(np.uint8)
    g = ((px >> 5) & 0x3F).astype(np.uint8)
    b = (px & 0x1F).astype(np.uint8)
    return np.dstack(((b << 3) | (b >> 2), (g << 2) | (g >> 4), (r << 3) | (r >> 2)))


def parse_packet(datagram: bytes):
    if len(datagram) < HEADER.size:
        return None
    magic, frame_id, packet_id, packet_count, width, height, fmt, reserved, payload_len = HEADER.unpack_from(datagram)
    payload = datagram[HEADER.size:]
    if magic != MAGIC or fmt != PIXEL_FORMAT_RGB565_BE or reserved != 0:
        return None
    if width == 0 or height == 0 or packet_count == 0 or packet_id >= packet_count:
        return None
    if payload_len != len(payload) or payload_len == 0 or payload_len & 1:
        return None
    return frame_id, packet_id, packet_count, width, height, payload


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--bind-ip", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=5001)
    ap.add_argument("--save-dir", type=Path, default=None)
    ap.add_argument("--latest-image", type=Path, default=None, help="overwrite one raw returned-frame PNG at most once per second")
    ap.add_argument("--status-json", type=Path, default=None, help="write receive status once per second")
    ap.add_argument("--no-window", action="store_true")
    ap.add_argument("--timeout", type=float, default=1.0)
    args = ap.parse_args()
    if args.timeout <= 0:
        raise SystemExit("frame timeout must be positive")
    if cv2 is None and (not args.no_window or args.save_dir is not None or args.latest_image is not None):
        raise SystemExit("OpenCV is required for the display window; use --no-window to receive without display")

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    # A 720p RGB565 frame is 1.84 MB / 1317 UDP datagrams.  The default
    # 8-MB Windows receive queue is only a short burst cushion at 30 fps;
    # use a larger queue so one PNG write/window scheduling hiccup does not
    # immediately turn into an incomplete frame.
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 64 * 1024 * 1024)
    sock.bind((args.bind_ip, args.port))
    sock.settimeout(0.25)
    print(f"FPGA_VIDEO_RX protocol=VID0 listen={args.bind_ip}:{args.port}", flush=True)
    # Preallocate one bytearray per in-flight frame. This avoids retaining up
    # to 1317 Python payload objects and avoids a second full-frame b"".join()
    # allocation at completion. The capacity is bounded for long-running GUI
    # use; a lost packet can never create an unbounded queue.
    assembler = VideoPacketAssembler(width=1280, height=720, payload=1400,
                                     magic=MAGIC, timeout=args.timeout,
                                     capacity=8)
    receive_buffer = bytearray(2048)
    receive_view = memoryview(receive_buffer)
    dropped_frames = 0
    shown_count = 0
    datagrams = 0
    invalid_packets = 0
    last_frame_id = None
    last_frame_at = None
    last_raw_sha256 = None
    report_at = time.monotonic()
    cleanup_at = report_at
    latest_image = None
    rate = 0.0
    next_gui_poll = 0.0
    if not args.no_window:
        cv2.namedWindow("FPGA HDMI mirror", cv2.WINDOW_NORMAL)
        cv2.resizeWindow("FPGA HDMI mirror", 1152, 648)
        waiting = np.zeros((720, 1280, 3), dtype=np.uint8)
        cv2.putText(waiting, "Waiting for FPGA returned video (UDP 5001)", (45, 340), cv2.FONT_HERSHEY_SIMPLEX, 1, (0, 220, 255), 2, cv2.LINE_AA)
        cv2.imshow("FPGA HDMI mirror", waiting)
        cv2.waitKey(1)

    try:
        while True:
            now = time.monotonic()
            if now - cleanup_at >= 0.25:
                dropped_frames += len(assembler.expire(now))
                cleanup_at = now
            if now - report_at >= 1.0:
                rate = shown_count / (now - report_at)
                age = None if last_frame_at is None else now - last_frame_at
                counters = assembler.counters
                status = dict(protocol="VID0", port=args.port, datagrams=counters['packets'],
                              received_packets=max(0, counters['packets'] - counters['invalid'] - counters['duplicates']),
                              complete_frames=counters['completed'],
                              dropped_frames=dropped_frames, invalid_packets=counters['invalid'],
                              pending_frames=len(assembler.pending), last_frame_id=last_frame_id,
                              last_frame_age_seconds=age, preview_fps=rate,
                              last_raw_sha256=last_raw_sha256,
                              updated_at=time.strftime("%Y-%m-%d %H:%M:%S"))
                print("RX_STATUS " + json.dumps(status), flush=True)
                if args.status_json is not None:
                    args.status_json.parent.mkdir(parents=True, exist_ok=True)
                    tmp = args.status_json.with_suffix(args.status_json.suffix + ".tmp")
                    tmp.write_text(json.dumps(status, indent=2), encoding="utf-8")
                    tmp.replace(args.status_json)
                if args.latest_image is not None and latest_image is not None:
                    args.latest_image.parent.mkdir(parents=True, exist_ok=True)
                    tmp = args.latest_image.with_name(args.latest_image.stem + ".tmp.png")
                    if not cv2.imwrite(str(tmp), latest_image):
                        raise RuntimeError("failed to save latest returned frame")
                    tmp.replace(args.latest_image)
                report_at = now
                shown_count = 0
            if not args.no_window:
                # GUI waits must not run for every one of the ~40k UDP packets/s.
                keep_open, next_gui_poll = poll_window_events(cv2, now, next_gui_poll)
                if not keep_open:
                    break
            try:
                received_len, peer = sock.recvfrom_into(receive_buffer)
            except socket.timeout:
                continue
            result = assembler.feed(receive_view[:received_len], time.monotonic())
            if result is None:
                continue
            frame_id, raw, completed_at, ordinal = result
            image = rgb565_be_to_bgr(raw, 1280, 720)
            completed_frames = assembler.counters['completed']
            shown_count += 1
            last_frame_id = frame_id
            last_frame_at = completed_at
            last_raw_sha256 = hashlib.sha256(raw).hexdigest()
            latest_image = image
            if args.save_dir is not None:
                args.save_dir.mkdir(parents=True, exist_ok=True)
                cv2.imwrite(str(args.save_dir / f"fpga_{frame_id:08d}.png"), image)
            if not args.no_window:
                view = image.copy()
                cv2.putText(view, f"FPGA HDMI mirror  frame={frame_id}  1280x720", (12, 28), cv2.FONT_HERSHEY_SIMPLEX, 0.65, (0, 255, 0), 2, cv2.LINE_AA)
                cv2.imshow("FPGA HDMI mirror", view)
    except KeyboardInterrupt:
        pass
    finally:
        sock.close()
        if cv2 is not None and not args.no_window:
            cv2.destroyAllWindows()
    counters = assembler.counters
    print(f"DONE packets={counters['packets']} complete_frames={counters['completed']} dropped_frames={dropped_frames}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
