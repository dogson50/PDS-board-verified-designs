#!/usr/bin/env python3
"""USB camera -> host face boxes -> validated B044 CAM0 transport.

The FPGA receives ordinary CAM0 RGB565 frames. Face detection and rectangle
rendering stay on the Windows host, so this first integration milestone does
not add latency or timing risk to the D750/LCD/video RTL. The proven B044
native Winsock sender remains the only component that emits UDP packets.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time

import cv2
import numpy as np


ROOT = Path(__file__).resolve().parents[2]
TRANSPORT_ROOT = ROOT / "v0.2.0-r0-ethernet-camera-720p" / "tools"
if str(TRANSPORT_ROOT) not in sys.path:
    sys.path.insert(0, str(TRANSPORT_ROOT))

try:
    from pc_camera_native_winsock import SharedFrameRing
    from pc_video_sender_a092 import bgr_to_rgb565_be
except ImportError as exc:  # pragma: no cover - exercised on a bad package
    raise SystemExit(f"B044 transport tools are missing: {TRANSPORT_ROOT}: {exc}")


NATIVE_DEFAULT = TRANSPORT_ROOT / "native_winsock_wirepaced_v2_sender.exe"
DEFAULT_MODEL = Path(__file__).resolve().parent / "models" / "face_detection_yunet_2023mar.onnx"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def configure_camera(cap: cv2.VideoCapture, width: int, height: int, fps: float,
                     fourcc: str = "MJPG") -> dict:
    if fourcc != "auto":
        cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*fourcc))
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, width)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
    cap.set(cv2.CAP_PROP_FPS, fps)
    # DirectShow devices differ in which controls they accept. Record the
    # negotiated values rather than claiming every setter succeeded.
    return {
        "width": int(cap.get(cv2.CAP_PROP_FRAME_WIDTH)),
        "height": int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT)),
        "fps": float(cap.get(cv2.CAP_PROP_FPS)),
        "backend": cap.getBackendName(),
        "fourcc": "".join(chr((int(cap.get(cv2.CAP_PROP_FOURCC)) >> (8 * n)) & 255) for n in range(4)),
    }


def make_detector(model: Path, model_type: str, width: int, height: int,
                  score_threshold: float, nms_threshold: float, top_k: int):
    resolved = model_type
    if resolved == "auto":
        resolved = "yunet" if model.suffix.lower() == ".onnx" else "haar"
    if resolved == "yunet":
        if not hasattr(cv2, "FaceDetectorYN_create"):
            raise RuntimeError(
                "this OpenCV build has no FaceDetectorYN_create; install opencv-python >= 4.5"
            )
        detector = cv2.FaceDetectorYN_create(
            str(model), "", (int(width), int(height)),
            float(score_threshold), float(nms_threshold), int(top_k)
        )
        return resolved, detector
    if resolved == "haar":
        detector = cv2.CascadeClassifier(str(model))
        if detector.empty():
            raise RuntimeError(f"failed to load Haar cascade: {model}")
        return resolved, detector
    raise ValueError(f"unsupported model type: {model_type}")


def detect_and_draw(frame, detector, detector_type: str, detect_width: int,
                    min_size: int, min_score: float,
                    color: tuple[int, int, int]) -> list[tuple[int, int, int, int, float]]:
    height, width = frame.shape[:2]
    if detector_type == "yunet":
        scale = min(1.0, detect_width / float(width))
        work = frame if scale == 1.0 else cv2.resize(
            frame, (round(width * scale), round(height * scale)), interpolation=cv2.INTER_AREA
        )
        detector.setInputSize((work.shape[1], work.shape[0]))
        _shape, detections = detector.detect(work)
        result: list[tuple[int, int, int, int, float]] = []
        for detection in [] if detections is None else detections:
            # YuNet: xywh, five landmark pairs, then confidence at column 14.
            x, y, w, h = [float(value) / scale for value in detection[:4]]
            score = float(detection[-1])
            if score < min_score:
                continue
            box = (round(x), round(y), round(w), round(h), score)
            result.append(box)
            bx, by, bw, bh, _ = box
            cv2.rectangle(frame, (bx, by), (bx + bw, by + bh), color, 3)
            cv2.putText(frame, f"face {score:.2f}", (bx, max(24, by - 8)),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.75, color, 2, cv2.LINE_AA)
        return result

    scale = min(1.0, detect_width / float(width))
    work = frame if scale == 1.0 else cv2.resize(
        frame, (int(width * scale), int(height * scale)), interpolation=cv2.INTER_AREA
    )
    gray = cv2.equalizeHist(cv2.cvtColor(work, cv2.COLOR_BGR2GRAY))
    boxes = detector.detectMultiScale(
        gray, scaleFactor=1.10, minNeighbors=5,
        minSize=(min_size, min_size), flags=cv2.CASCADE_SCALE_IMAGE,
    )
    result = []
    inv = 1.0 / scale
    for x, y, w, h in boxes:
        bx, by, bw, bh = round(x * inv), round(y * inv), round(w * inv), round(h * inv)
        result.append((bx, by, bw, bh, 1.0))
        cv2.rectangle(frame, (bx, by), (bx + bw, by + bh), color, 3)
        cv2.putText(frame, "face", (bx, max(24, by - 8)),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.75, color, 2, cv2.LINE_AA)
    return result


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--camera", type=int, default=0)
    parser.add_argument("--width", type=int, default=1280)
    parser.add_argument("--height", type=int, default=720)
    parser.add_argument("--fps", type=float, default=30.0)
    parser.add_argument("--camera-fourcc", choices=("MJPG", "YUY2", "auto"), default="MJPG")
    parser.add_argument("--target-ip", default="169.254.82.2")
    parser.add_argument("--target-port", type=int, default=5000)
    parser.add_argument("--bind-ip", default="169.254.82.148")
    parser.add_argument("--interface-mac", default="B0-25-AA-9B-FC-6A")
    parser.add_argument("--native-exe", type=Path, default=NATIVE_DEFAULT)
    parser.add_argument("--model", type=Path, default=DEFAULT_MODEL)
    parser.add_argument("--model-type", choices=("auto", "yunet", "haar"), default="auto")
    parser.add_argument("--score-threshold", type=float, default=0.75)
    parser.add_argument("--nms-threshold", type=float, default=0.3)
    parser.add_argument("--top-k", type=int, default=5000)
    parser.add_argument("--detect-width", type=int, default=640)
    parser.add_argument("--opencv-threads", type=int, default=4)
    parser.add_argument("--min-face", type=int, default=32)
    parser.add_argument("--frames", type=int, default=0, help="0 means until Ctrl-C")
    parser.add_argument("--duration", type=float, default=0.0,
                        help="seconds; 0 means no duration limit")
    parser.add_argument("--status-json", type=Path, default=None)
    parser.add_argument("--stop-file", type=Path, help="stop gracefully when this local file exists")
    parser.add_argument("--skip-link-check", action="store_true",
                        help="only for offline self-test; never use for board acceptance")
    parser.add_argument("--self-test", action="store_true",
                        help="validate model, RGB565 conversion and metadata without a camera")
    parser.add_argument("--camera-probe", action="store_true",
                        help="test the real USB camera and YuNet without starting network transmission")
    return parser.parse_args()


def write_status(path: Path | None, status: dict) -> None:
    if path is None:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(status, indent=2, ensure_ascii=False), encoding="utf-8")
    # Windows readers/virus scanners can briefly deny rename of an open file.
    for attempt in range(8):
        try:
            temporary.replace(path)
            return
        except PermissionError:
            if attempt == 7:
                raise
            time.sleep(.005 * (attempt + 1))


def self_test(args: argparse.Namespace, detector_type: str, detector) -> int:
    frame = np.zeros((args.height, args.width, 3), dtype=np.uint8)
    frame[:, :, 0] = 32
    frame[:, :, 1] = 64
    frame[:, :, 2] = 128
    boxes = detect_and_draw(frame, detector, detector_type, args.detect_width,
                            args.min_face, args.score_threshold, (0, 255, 0))
    payload = bgr_to_rgb565_be(frame)
    if len(payload) != args.width * args.height * 2:
        raise RuntimeError("RGB565 conversion produced an unexpected frame size")
    print(json.dumps({
        "status": "PASS", "mode": "self-test", "opencv": cv2.__version__,
        "model": str(args.model), "detector_type": detector_type,
        "model_sha256": sha256(args.model), "frame_bytes": len(payload),
        "boxes": len(boxes),
    }, ensure_ascii=False))
    return 0


def main() -> int:
    args = parse_args()
    if args.width <= 0 or args.height <= 0 or args.fps <= 0:
        raise SystemExit("width/height/fps must be positive")
    if args.frames < 0 or args.duration < 0:
        raise SystemExit("frames/duration must be non-negative")
    if args.opencv_threads < 1:
        raise SystemExit("opencv-threads must be positive")
    cv2.setNumThreads(args.opencv_threads)
    if not args.model.is_file():
        raise SystemExit(f"face detector model not found: {args.model}")
    try:
        detector_type, detector = make_detector(
            args.model, args.model_type, args.width, args.height,
            args.score_threshold, args.nms_threshold, args.top_k
        )
    except (RuntimeError, ValueError) as exc:
        raise SystemExit(str(exc))
    if args.self_test:
        return self_test(args, detector_type, detector)
    if args.detect_width <= 0:
        raise SystemExit("detect-width must be positive")
    if args.camera_probe:
        return camera_probe(args, detector_type, detector)
    if not args.native_exe.is_file():
        raise SystemExit(f"validated native sender not found: {args.native_exe}")
    link_snapshot = None
    if not args.skip_link_check:
        from board_link_v06 import require_board_link
        link_snapshot = require_board_link(args.bind_ip, args.target_ip, args.interface_mac)

    cap = cv2.VideoCapture(args.camera, cv2.CAP_DSHOW)
    if not cap.isOpened():
        raise SystemExit(f"cannot open USB camera index {args.camera}")
    camera_info = configure_camera(cap, args.width, args.height, args.fps, args.camera_fourcc)
    frame_bytes = args.width * args.height * 2
    shared_name = f"PDS_FACE_CAM0_{os.getpid()}_{time.time_ns()}"
    ring = SharedFrameRing(shared_name, frame_bytes)
    native_cmd = [
        str(args.native_exe), "--shared-memory-rgb565", "--shared-name", shared_name,
        "--target-ip", args.target_ip, "--target-port", str(args.target_port),
        "--bind-ip", args.bind_ip, "--width", str(args.width),
        "--height", str(args.height), "--fps", str(args.fps),
        "--payload-size", "1400", "--frames", str(args.frames),
        "--send-buffer-bytes", "262144", "--packet-gap-us", "0",
        "--packet-period-us", "20", "--wait-mode", "high-res",
    ]
    sender = subprocess.Popen(native_cmd, cwd=str(args.native_exe.parent))
    status = {
        "status": "RUNNING", "started": time.time(),
        "scope": "Real USB camera, host YuNet boxes and CAM0 UDP submission; physical FPGA HDMI acceptance is separate",
        "camera": {"index": args.camera, **camera_info},
        "opencv": cv2.__version__, "model": str(args.model.resolve()),
        "opencv_threads": cv2.getNumThreads(), "detect_width": args.detect_width,
        "detector_type": detector_type, "model_sha256": sha256(args.model),
        "transport": {"target_ip": args.target_ip, "target_port": args.target_port,
                       "bind_ip": args.bind_ip, "native_sender": str(args.native_exe.resolve()),
                       "native_sender_sha256": sha256(args.native_exe), "link_preflight": link_snapshot},
        "frames_captured": 0, "faces_detected": 0, "frames_with_face": 0,
        "face_boxes": [], "last_face_boxes": [], "face_presence_changes": [],
        "max_inter_frame_gap_s": 0.0, "errors": [],
    }
    started = time.monotonic()
    last_frame_at = None
    last_presence = None
    try:
        ring.open_events(sender)
        while args.frames == 0 or status["frames_captured"] < args.frames:
            if args.stop_file and args.stop_file.exists():
                status["stopped_by"] = "stop-file"
                break
            if args.duration and time.monotonic() - started >= args.duration:
                break
            if sender.poll() is not None:
                raise RuntimeError(f"native sender exited rc={sender.returncode}")
            ok, frame = cap.read()
            if not ok or frame is None:
                raise RuntimeError("USB camera read failed")
            if frame.shape[:2] != (args.height, args.width):
                frame = cv2.resize(frame, (args.width, args.height), interpolation=cv2.INTER_AREA)
            boxes = detect_and_draw(frame, detector, detector_type, args.detect_width,
                                    args.min_face, args.score_threshold, (0, 255, 0))
            raw = bgr_to_rgb565_be(frame)
            slot = status["frames_captured"] & 1
            ring.write_frame(slot, raw)
            status["frames_captured"] += 1
            status["faces_detected"] += len(boxes)
            status["frames_with_face"] += int(bool(boxes))
            now = time.monotonic()
            elapsed = now - started
            if last_frame_at is not None:
                status["max_inter_frame_gap_s"] = max(status["max_inter_frame_gap_s"], now - last_frame_at)
            last_frame_at = now
            presence = bool(boxes)
            if presence != last_presence and len(status["face_presence_changes"]) < 64:
                status["face_presence_changes"].append({"frame": status["frames_captured"],
                                                         "elapsed_s": elapsed, "face_present": presence})
            last_presence = presence
            status.update(last_face_boxes=boxes, last_frame_unix=time.time(), elapsed_s=elapsed,
                          capture_fps=status["frames_captured"] / max(elapsed, 1e-9))
            if len(status["face_boxes"]) < 16:
                status["face_boxes"].append({"frame": status["frames_captured"], "boxes": boxes})
            write_status(args.status_json, status)
    except KeyboardInterrupt:
        status["stopped_by"] = "Ctrl-C"
    except Exception as exc:
        status["status"] = "FAIL"
        status["errors"].append(str(exc))
        raise
    finally:
        cap.release()
        if sender.poll() is None:
            sender.terminate()
        try:
            sender.wait(timeout=10)
        except subprocess.TimeoutExpired:
            sender.kill()
            sender.wait(timeout=5)
        ring.close()
        write_status(args.status_json, status)
    elapsed = max(time.monotonic() - started, 1e-9)
    status.update({"status": "PASS", "ended": time.time(),
                   "elapsed_s": elapsed,
                   "capture_fps": status["frames_captured"] / elapsed,
                   "sender_rc": sender.returncode})
    write_status(args.status_json, status)
    print(json.dumps(status, indent=2, ensure_ascii=False))
    return 0


def camera_probe(args: argparse.Namespace, detector_type: str, detector) -> int:
    cap = cv2.VideoCapture(args.camera, cv2.CAP_DSHOW)
    status = {"status": "RUNNING", "scope": "real USB camera and host YuNet only; no FPGA/HDMI claim",
              "model_sha256": sha256(args.model), "frames_captured": 0,
              "frames_with_face": 0, "errors": [], "detector_type": detector_type,
              "opencv_threads": cv2.getNumThreads(), "detect_width": args.detect_width,
              "stage_seconds": {"capture": 0.0, "detect_draw": 0.0, "rgb565": 0.0}}
    started = time.monotonic()
    try:
        if not cap.isOpened():
            raise RuntimeError(f"cannot open USB camera index {args.camera}")
        status["camera"] = configure_camera(cap, args.width, args.height, args.fps, args.camera_fourcc)
        duration = args.duration or 10.0
        while time.monotonic() - started < duration:
            if args.frames and status["frames_captured"] >= args.frames:
                break
            before = time.monotonic()
            ok, frame = cap.read()
            status["stage_seconds"]["capture"] += time.monotonic() - before
            if not ok or frame is None:
                raise RuntimeError("USB camera read failed")
            status["actual_frame_size"] = [frame.shape[1], frame.shape[0]]
            if frame.shape[:2] != (args.height, args.width):
                frame = cv2.resize(frame, (args.width, args.height), interpolation=cv2.INTER_AREA)
            before = time.monotonic()
            boxes = detect_and_draw(frame, detector, detector_type, args.detect_width,
                                    args.min_face, args.score_threshold, (0, 255, 0))
            status["stage_seconds"]["detect_draw"] += time.monotonic() - before
            before = time.monotonic()
            if len(bgr_to_rgb565_be(frame)) != args.width * args.height * 2:
                raise RuntimeError("RGB565 payload size mismatch")
            status["stage_seconds"]["rgb565"] += time.monotonic() - before
            status["frames_captured"] += 1
            status["frames_with_face"] += int(bool(boxes))
            status["last_face_boxes"] = boxes
        if not status["frames_captured"]:
            raise RuntimeError("no real camera frames captured")
        status["status"] = "PASS"
    except Exception as exc:
        status["status"] = "FAIL"
        status["errors"].append(str(exc))
    finally:
        cap.release()
        status["elapsed_s"] = time.monotonic() - started
        status["capture_fps"] = status["frames_captured"] / max(status["elapsed_s"], 1e-9)
        write_status(args.status_json, status)
        print(json.dumps(status, indent=2, ensure_ascii=False))
    return 0 if status["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
