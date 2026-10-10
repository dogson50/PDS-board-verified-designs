#!/usr/bin/env python3
"""A053 PC -> PGL200Pro RGB565 UDP video sender.

The default source is a deterministic eight-bar test image.  Use
--source camera after the FPGA has displayed the test image correctly.
"""
from __future__ import annotations

import argparse
import socket
import struct
import time
import math
import ipaddress
from pathlib import Path

import numpy as np

try:
    import cv2
except ImportError:
    cv2 = None

MAGIC = b"CAM0"
PIXEL_FORMAT_RGB565_BE = 1
HEADER = struct.Struct(">4sIHHHHBBH")


def colorbar(width: int, height: int) -> np.ndarray:
    colors = np.array(
        [
            [0, 0, 0],
            [255, 255, 255],
            [0, 0, 255],       # BGR: red
            [0, 255, 0],
            [255, 0, 0],       # BGR: blue
            [0, 255, 255],     # BGR: yellow
            [255, 255, 0],     # BGR: cyan
            [255, 0, 255],     # BGR: magenta
        ],
        dtype=np.uint8,
    )
    image = np.empty((height, width, 3), dtype=np.uint8)
    edges = np.linspace(0, width, len(colors) + 1, dtype=int)
    for i, color in enumerate(colors):
        image[:, edges[i]:edges[i + 1], :] = color
    return image


def bgr_to_rgb565_be(image: np.ndarray) -> bytes:
    # Native OpenCV packing removes the three full uint16 component arrays.
    # Windows/OpenCV BGR565 bytes are little-endian; byte-swap explicitly for
    # the unchanged CAM0 big-endian wire format. Exhaustive RGB8 equivalence
    # and actual camera-frame comparisons are in test_rgb565_native_pack.py.
    if cv2 is not None and image.dtype == np.uint8 and image.ndim == 3 and image.shape[2] == 3:
        packed = cv2.cvtColor(image, cv2.COLOR_BGR2BGR565)
        return packed.view("<u2").byteswap().tobytes()
    b = image[:, :, 0].astype(np.uint16) >> 3
    g = image[:, :, 1].astype(np.uint16) >> 2
    r = image[:, :, 2].astype(np.uint16) >> 3
    packed = (r << 11) | (g << 5) | b
    return packed.astype(">u2", copy=False).tobytes()


def make_frame(source: str, camera: int, width: int, height: int) -> tuple[bytes, object]:
    if source == "colorbar":
        image = colorbar(width, height)
        return bgr_to_rgb565_be(image), image
    if cv2 is None:
        raise RuntimeError("--source camera requires opencv-python")
    cap = cv2.VideoCapture(camera, cv2.CAP_DSHOW)
    if not cap.isOpened():
        raise RuntimeError(f"cannot open camera index {camera}")
    try:
        cap.set(cv2.CAP_PROP_FRAME_WIDTH, width)
        cap.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
        ok, image = cap.read()
        if not ok:
            raise RuntimeError("camera read failed")
        image = cv2.resize(image, (width, height), interpolation=cv2.INTER_AREA)
        return bgr_to_rgb565_be(image), image
    finally:
        cap.release()


def configure_camera(cap, exposure: float | None, gain: float | None, gamma: float | None) -> None:
    """Apply optional DirectShow camera controls before streaming.

    Many Windows webcams expose manual exposure as a negative logarithmic
    value.  DirectShow commonly needs auto-exposure disabled first; OpenCV
    reports the property as -1 even when setting it succeeds, so the setter
    return value and the requested values are logged by VideoSource.
    """
    if exposure is not None or gain is not None:
        # This capture uses CAP_DSHOW: 0 means manual, 1 means automatic.
        # 0.75 rounds to 1 in cap_dshow.cpp and enabled automatic exposure.
        cap.set(cv2.CAP_PROP_AUTO_EXPOSURE, 0.0)
    if exposure is not None:
        cap.set(cv2.CAP_PROP_EXPOSURE, exposure)
    if gain is not None:
        cap.set(cv2.CAP_PROP_GAIN, gain)
    if gamma is not None:
        cap.set(cv2.CAP_PROP_GAMMA, gamma)


class VideoSource:
    """Keep a webcam open for the whole stream; never reopen it per frame."""

    def __init__(self, source: str, camera: int, width: int, height: int,
                 exposure: float | None = None, gain: float | None = None,
                 gamma: float | None = None, fps: float | None = None):
        self.width, self.height = width, height
        self.cap = None
        self.cached = None
        if source == "colorbar":
            image = colorbar(width, height)
            self.cached = (bgr_to_rgb565_be(image), image)
        else:
            if cv2 is None:
                raise RuntimeError("--source camera requires opencv-python")
            self.cap = cv2.VideoCapture(camera, cv2.CAP_DSHOW)
            if not self.cap.isOpened():
                self.close()
                raise RuntimeError(f"cannot open camera index {camera}")
            self.cap.set(cv2.CAP_PROP_FRAME_WIDTH, width)
            self.cap.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
            # DirectShow webcams commonly fall back to a 10-fps mode when
            # only the geometry is requested.  Explicitly request the stream
            # cadence so the long-running camera path does not silently feed
            # the FPGA at the driver's low default rate.
            if fps is not None and math.isfinite(fps) and fps > 0:
                self.cap.set(cv2.CAP_PROP_FPS, fps)
            configure_camera(self.cap, exposure, gain, gamma)
            print(
                f"CAMERA_CTRL exposure={exposure} gain={gain} gamma={gamma} "
                f"reported_exposure={self.cap.get(cv2.CAP_PROP_EXPOSURE)} "
                f"reported_gain={self.cap.get(cv2.CAP_PROP_GAIN)} "
                f"reported_fps={self.cap.get(cv2.CAP_PROP_FPS)} "
                f"reported_gamma={self.cap.get(cv2.CAP_PROP_GAMMA)}",
                flush=True,
            )

    def read(self) -> tuple[bytes, object]:
        if self.cached is not None:
            return self.cached
        ok, image = self.cap.read()
        if not ok or image is None:
            raise RuntimeError("camera read failed")
        if image.shape[:2] != (self.height, self.width):
            image = cv2.resize(image, (self.width, self.height), interpolation=cv2.INTER_AREA)
        return bgr_to_rgb565_be(image), image

    def close(self) -> None:
        if self.cap is not None:
            self.cap.release()
            self.cap = None


def send_frame(sock: socket.socket, target: tuple[str, int], frame_id: int,
               raw: bytes, width: int, height: int, payload_size: int,
               packet_gap_us: float = 0.0, connected: bool = False,
               redundancy: bool = False, burst_packets: int = 0,
               burst_pause_ms: float = 0.0) -> int:
    if len(raw) != width * height * 2:
        raise ValueError("RGB565 frame length does not match geometry")
    # 1452 bytes is the largest even RGB565 payload that fits in a normal
    # 1500-byte Ethernet MTU after the 20-byte CAM0 header and UDP/IP
    # headers.  Keep the sender-side guard aligned with the A253 FPGA parser;
    # smaller payloads remain valid for older candidates.
    if payload_size <= 0 or payload_size > 1452 or payload_size % 2:
        raise ValueError("payload size must be even and at most 1452 bytes")
    total = (len(raw) + payload_size - 1) // payload_size
    if total > 0xFFFF:
        raise ValueError("too many UDP packets in one frame")
    sent_datagrams = 0
    total_datagrams = total * (2 if redundancy else 1)
    for packet_id in range(total):
        payload = raw[packet_id * payload_size:(packet_id + 1) * payload_size]
        copies = 2 if redundancy else 1
        for copy_id in range(copies):
            flags = 1 if copy_id else 0
            wire_payload = bytes(byte ^ 0xFF for byte in payload) if copy_id else payload
            header = HEADER.pack(
                MAGIC, frame_id & 0xFFFFFFFF, packet_id, total,
                width, height, PIXEL_FORMAT_RGB565_BE, flags, len(wire_payload)
            )
            datagram = header + wire_payload
            # At sustained 1280x720 traffic Windows can transiently report
            # WSAENOBUFS/10055 when the NIC transmit queue is full.  Treat that as
            # back-pressure, not a fatal camera failure: wait briefly and retry
            # the same packet.  Without this loop the one-command long-run wrapper
            # exits after a few seconds even though the FPGA link is still alive.
            while True:
                try:
                    sent = sock.send(datagram) if connected else sock.sendto(datagram, target)
                    break
                except OSError as exc:
                    if getattr(exc, "winerror", None) != 10055 and getattr(exc, "errno", None) != 10055:
                        raise
                    time.sleep(0.001)
            if sent != len(datagram):
                raise RuntimeError("short UDP datagram send")
            sent_datagrams += 1
            # A Realtek 1-GbE adapter may have fewer TX descriptors than one
            # 720p frame's UDP packet burst.  A millisecond pause between
            # modest bursts prevents the host ring from overflowing without
            # lowering the frame cadence; this is deliberately different from
            # the old sub-millisecond busy-spin diagnostic gap.
            if (burst_packets > 0 and burst_pause_ms > 0 and
                    sent_datagrams < total_datagrams and
                    sent_datagrams % burst_packets == 0):
                time.sleep(burst_pause_ms / 1000.0)
            if packet_gap_us > 0 and (packet_id + 1 < total or copy_id + 1 < copies):
                # time.sleep() rounds a 2-10 us request to the Windows timer
                # quantum (often ~1 ms), collapsing a nominal 30 FPS stream to
                # about 1 FPS. Use a short monotonic spin for sub-millisecond
                # Ethernet pacing; the default remains zero gap.
                deadline = time.perf_counter() + packet_gap_us / 1_000_000.0
                while time.perf_counter() < deadline:
                    pass
    return total


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", choices=("colorbar", "camera"), default="camera")
    ap.add_argument("--camera", type=int, default=0)
    ap.add_argument("--camera-exposure", type=float, default=-6.0,
                    help="optional DirectShow manual exposure value; try -6 for this webcam")
    ap.add_argument("--camera-gain", type=float, default=0.0,
                    help="optional DirectShow gain value; 0 reduces bright-scene gain")
    ap.add_argument("--camera-gamma", type=float, default=None,
                    help="optional camera-driver gamma value; unset leaves the driver default")
    ap.add_argument("--target-ip", default="192.168.137.255")
    ap.add_argument("--broadcast", action="store_true", help="enable IPv4 broadcast on the UDP socket")
    ap.add_argument("--connected", action="store_true", help="connect the UDP socket once and use send; unicast requires resolved ARP/static neighbor")
    ap.add_argument("--target-port", type=int, default=5000)
    ap.add_argument("--bind-ip", default="192.168.137.1", help="IPv4 address of the directly connected Ethernet adapter; empty lets the OS choose")
    ap.add_argument("--packet-gap-us", type=float, default=0.0, help="optional pacing between datagrams; Windows sleep granularity limits accuracy")
    ap.add_argument("--burst-packets", type=int, default=0,
                    help="pause after this many datagrams in a frame; 0 disables burst pacing")
    ap.add_argument("--burst-pause-ms", type=float, default=0.0,
                    help="millisecond pause used with --burst-packets")
    ap.add_argument("--send-buffer-bytes", type=int, default=262144,
                    help="UDP socket send buffer; a bounded value applies host-side back-pressure")
    ap.add_argument("--width", type=int, default=1280)
    ap.add_argument("--height", type=int, default=720)
    ap.add_argument("--fps", type=float, default=30.0)
    ap.add_argument("--payload-size", type=int, default=1400)
    ap.add_argument("--redundancy", action="store_true",
                    help="send an immediate complemented copy of every CAM0 packet (A258 diagnostic only)")
    ap.add_argument("--frames", type=int, default=0, help="0 means run until Ctrl-C")
    ap.add_argument("--preview", action="store_true")
    args = ap.parse_args()
    if args.payload_size < 256 or args.payload_size > 1452 or args.payload_size % 2:
        raise SystemExit("payload size must be even, between 256 and 1452")
    if not math.isfinite(args.fps) or args.fps <= 0:
        raise SystemExit("fps must be finite and positive")
    if args.width <= 0 or args.height <= 0 or args.width > 65535 or args.height > 65535:
        raise SystemExit("geometry must fit positive 16-bit width/height")
    if args.frames < 0 or not 1 <= args.target_port <= 65535:
        raise SystemExit("invalid frame limit or UDP port")
    if not math.isfinite(args.packet_gap_us) or args.packet_gap_us < 0:
        raise SystemExit("packet gap must be finite and non-negative")
    if args.burst_packets < 0 or not math.isfinite(args.burst_pause_ms) or args.burst_pause_ms < 0:
        raise SystemExit("burst pacing must be non-negative")
    if (args.burst_packets == 0) != (args.burst_pause_ms == 0):
        raise SystemExit("specify both --burst-packets and --burst-pause-ms, or neither")
    if args.send_buffer_bytes < 4096:
        raise SystemExit("send buffer must be at least 4096 bytes")
    ipaddress.IPv4Address(args.target_ip)
    if args.bind_ip:
        ipaddress.IPv4Address(args.bind_ip)

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    # Do not queue an entire 720p frame in the Windows/Realtek transmit path.
    # send() returning only means that Windows accepted the datagram into its
    # socket/driver path; a very large buffer lets the application outrun the
    # adapter and turns a burst into OutboundPacketErrors.  A bounded buffer
    # makes send() apply back-pressure while retaining UDP packet boundaries.
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, args.send_buffer_bytes)
    actual_send_buffer = sock.getsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF)
    if args.broadcast or args.target_ip.endswith(".255"):
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    if args.bind_ip:
        sock.bind((args.bind_ip, 0))
    target = (args.target_ip, args.target_port)
    if args.connected:
        sock.connect(target)
    frame_id = 0
    sent_frames = 0
    deadline = time.monotonic()
    print(f"PC_VIDEO protocol=CAM0 source={args.source} target={target} bind={sock.getsockname()} geometry={args.width}x{args.height} fps={args.fps} sendbuf_requested={args.send_buffer_bytes} sendbuf_actual={actual_send_buffer}", flush=True)
    source = None
    try:
        source = VideoSource(
            args.source, args.camera, args.width, args.height,
            exposure=args.camera_exposure, gain=args.camera_gain,
            gamma=args.camera_gamma, fps=args.fps,
        )
        while args.frames == 0 or sent_frames < args.frames:
            raw, image = source.read()
            packets = send_frame(sock, target, frame_id, raw, args.width, args.height,
                                 args.payload_size, args.packet_gap_us,
                                 connected=args.connected, redundancy=args.redundancy,
                                 burst_packets=args.burst_packets,
                                 burst_pause_ms=args.burst_pause_ms)
            sent_frames += 1
            if sent_frames == 1 or sent_frames % 10 == 0:
                print(f"frame={frame_id} bytes={len(raw)} packets={packets}", flush=True)
            if args.preview and cv2 is not None:
                cv2.imshow("PC video -> FPGA", image)
                if cv2.waitKey(1) & 0xFF == 27:
                    break
            frame_id = (frame_id + 1) & 0xFFFFFFFF
            deadline = max(deadline + 1.0 / args.fps, time.monotonic())
            delay = deadline - time.monotonic()
            if delay > 0:
                time.sleep(delay)
    except KeyboardInterrupt:
        pass
    finally:
        if source is not None:
            source.close()
        sock.close()
        if args.preview and cv2 is not None:
            cv2.destroyAllWindows()
    print(f"DONE frames={sent_frames}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
