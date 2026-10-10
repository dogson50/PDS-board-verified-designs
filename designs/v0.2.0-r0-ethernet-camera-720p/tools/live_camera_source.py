"""Bounded camera preparation for the interactive B044 demo.

Exposure is calibrated before transmission, then frozen. Spatial denoising
has no temporal history, so it cannot leave motion trails. Transport still
uses the original bit-exact RGB565 packer and native two-slot sender.
"""
from __future__ import annotations

from collections import deque
import json
from pathlib import Path
import time

import cv2
import numpy as np
from pc_video_sender_a092 import bgr_to_rgb565_be


def atomic_json(path: Path, value: dict) -> None:
    tmp = path.with_suffix(path.suffix + '.tmp')
    tmp.write_text(json.dumps(value, indent=2), encoding='utf-8')
    tmp.replace(path)


def image_metrics(image) -> dict:
    small = image[::8, ::8]
    gray = cv2.cvtColor(small, cv2.COLOR_BGR2GRAY)
    h, w = gray.shape
    center = gray[h//4:3*h//4, w//4:3*w//4]
    return dict(mean_luma=round(float(gray.mean()), 2),
                p95_luma=round(float(np.percentile(gray, 95)), 2),
                center_p75=round(float(np.percentile(center, 75)), 2),
                clipped_luma_fraction=round(float((gray >= 250).mean()), 5),
                clipped_channel_fraction=round(float((small.max(axis=2) >= 250).mean()), 5))


def denoise_image(image, mode: str):
    if mode == 'none':
        return image
    # Small spatial support preserves edges without motion-history lag.
    return cv2.bilateralFilter(image, 5, 35, 2)


class LiveCameraSource:
    def __init__(self, camera: int, width: int, height: int, fps: float,
                 exposure: float, gain: float, calibrate: bool,
                 denoise: str, status_path: Path | None = None,
                 diagnostic_dir: Path | None = None):
        self.cap = None
        self.width, self.height = width, height
        self.denoise = denoise
        self.status_path = status_path
        self.processing_ms = deque(maxlen=120)
        self.capture_ms = deque(maxlen=120)
        self.handoff_ms = deque(maxlen=120)
        self.frames = 0
        self.report_frames = 0
        cv2.setNumThreads(2)
        self.record = dict(profile='live-quality', denoise=denoise,
                           brightness_boost=False, temporal_filter=False,
                           opencv_version=cv2.__version__)
        try:
            self.cap = cv2.VideoCapture(camera, cv2.CAP_DSHOW)
            if not self.cap.isOpened():
                raise RuntimeError(f'cannot open camera index {camera}')
            self.cap.set(cv2.CAP_PROP_FRAME_WIDTH, width)
            self.cap.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
            self.cap.set(cv2.CAP_PROP_FPS, fps)
            manual_ok = self.cap.set(cv2.CAP_PROP_AUTO_EXPOSURE, 0)
            gain_ok = self.cap.set(cv2.CAP_PROP_GAIN, gain)
            exposure_ok = self.cap.set(cv2.CAP_PROP_EXPOSURE, exposure)
            self.record.update(manual_exposure_setter_ok=bool(manual_ok),
                               exposure_setter_ok=bool(exposure_ok),
                               gain_setter_ok=bool(gain_ok))
            # Drain device negotiation and the controls' settling frames.
            for _ in range(24):
                image = self._read_image()
            trials = []
            for attempt in range(4):
                metrics = image_metrics(image)
                trials.append(dict(requested_exposure=exposure, **metrics))
                if not calibrate or not manual_ok or not exposure_ok:
                    break
                step = 0
                if metrics['clipped_luma_fraction'] > .01 or metrics['p95_luma'] > 240:
                    step = -1
                elif metrics['center_p75'] < 65 and metrics['clipped_channel_fraction'] < .005:
                    step = 1
                candidate = max(-9, min(-5, exposure + step))
                if candidate == exposure or attempt == 3:
                    break
                exposure_ok = self.cap.set(cv2.CAP_PROP_EXPOSURE, candidate)
                if not exposure_ok:
                    break
                exposure = candidate
                for _ in range(15):
                    image = self._read_image()
            self.record.update(requested_exposure=exposure,
                               reported_exposure=self.cap.get(cv2.CAP_PROP_EXPOSURE),
                               reported_gain=self.cap.get(cv2.CAP_PROP_GAIN),
                               reported_fps=self.cap.get(cv2.CAP_PROP_FPS),
                               actual_width=int(image.shape[1]), actual_height=int(image.shape[0]),
                               calibration_trials=trials, startup_metrics=image_metrics(image))
            print('CAMERA_LIVE_READY ' + json.dumps(self.record), flush=True)
            if diagnostic_dir is not None:
                diagnostic_dir.mkdir(parents=True, exist_ok=True)
                cv2.imwrite(str(diagnostic_dir/'camera_before_denoise.png'), image)
                cv2.imwrite(str(diagnostic_dir/'camera_after_denoise.png'), denoise_image(image, denoise))
            self.last_report = self.started = time.monotonic()
            self.last_metrics = image_metrics(image)
            self.report(0, 0, force=True)
        except BaseException:
            self.close()
            raise

    def _read_image(self):
        ok, image = self.cap.read()
        if not ok or image is None:
            raise RuntimeError('camera read failed')
        if image.shape[:2] != (self.height, self.width):
            image = cv2.resize(image, (self.width, self.height), interpolation=cv2.INTER_AREA)
        return image

    def read(self):
        tick = time.perf_counter()
        image = self._read_image()
        captured = time.perf_counter()
        processed = denoise_image(image, self.denoise)
        raw = bgr_to_rgb565_be(processed)
        self.capture_ms.append((captured-tick)*1000)
        self.processing_ms.append((time.perf_counter()-captured)*1000)
        if time.monotonic() - self.last_report >= 1:
            self.last_metrics = image_metrics(image)
        return raw, processed

    def report(self, frames: int, handoff_ms: float, *, force=False):
        self.handoff_ms.append(handoff_ms)
        now = time.monotonic()
        if not force and now - self.last_report < 1:
            return
        value = dict(self.record, frames_handed=frames,
                     input_fps=round((frames-self.report_frames)/max(now-self.last_report, 1e-6), 3),
                     elapsed_seconds=round(now-self.started, 3),
                     metrics=self.last_metrics, updated_at=time.strftime('%Y-%m-%d %H:%M:%S'))
        for label, samples in [('capture', self.capture_ms), ('processing', self.processing_ms), ('handoff', self.handoff_ms)]:
            if samples:
                value[label+'_ms_p50'] = round(float(np.percentile(samples, 50)), 3)
                value[label+'_ms_p95'] = round(float(np.percentile(samples, 95)), 3)
        if self.status_path is not None:
            atomic_json(self.status_path, value)
        self.report_frames, self.last_report = frames, now

    def close(self):
        if self.cap is not None:
            self.cap.release()
            self.cap = None
