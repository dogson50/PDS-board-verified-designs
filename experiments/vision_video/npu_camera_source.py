"""Latest raw USB frame plus the V1 RGB565 converter; no detector or drawing."""
import hashlib
import threading
import time

import cv2
from pc_video_sender_a092 import bgr_to_rgb565_be


class CameraSource:
    def __init__(self):
        self.backend_name='DirectShow'
        self.cap=cv2.VideoCapture(0,cv2.CAP_DSHOW)
        if not self.cap.isOpened():
            self.cap.release()
            self.backend_name='MSMF'
            self.cap=cv2.VideoCapture(0,cv2.CAP_MSMF)
        if not self.cap.isOpened():
            self.cap.release()
            raise RuntimeError('DirectShow/MSMF camera0 unavailable')
        self.cap.set(cv2.CAP_PROP_FOURCC,cv2.VideoWriter_fourcc(*'MJPG'))
        self.cap.set(cv2.CAP_PROP_FRAME_WIDTH,1280)
        self.cap.set(cv2.CAP_PROP_FRAME_HEIGHT,720)
        self.cap.set(cv2.CAP_PROP_FPS,30)
        self.stop=threading.Event()
        self.lock=threading.Lock()
        self.latest=None
        self.captured=0
        self.error=None
        self.thread=threading.Thread(target=self._capture,daemon=True)
        self.thread.start()

    def _capture(self):
        try:
            while not self.stop.is_set():
                ok,pixels=self.cap.read()
                if not ok or pixels.shape!=(720,1280,3):
                    raise RuntimeError('USB capture failed or dimensions changed')
                with self.lock:
                    self.captured+=1
                    self.latest=(time.monotonic(),time.time(),pixels,self.captured)
        except Exception as exc:
            self.error=repr(exc)

    def frame(self,out,index,retain_photo=True):
        deadline=time.monotonic()+3
        while time.monotonic()<deadline:
            if self.error:
                raise RuntimeError(self.error)
            with self.lock:
                item=self.latest
            if item and time.monotonic()-item[0]<.5:
                captured,utc,pixels,sequence=item
                packed=bgr_to_rgb565_be(pixels)
                path=out/('frame%d_input.rgb565'%index)
                path.write_bytes(packed)
                if retain_photo and not cv2.imwrite(str(out/('frame%d_raw.png'%index)),pixels):
                    raise RuntimeError('Failed to retain raw camera image')
                return packed,dict(input_sha256=hashlib.sha256(packed).hexdigest(),
                    capture_unix_seconds=utc,capture_monotonic_seconds=captured,capture_age_seconds=time.monotonic()-captured,
                    usb_sequence=sequence,input_file=path.name,
                    shape=list(pixels.shape),backend=self.backend_name,
                    host_inference=False,host_drawing=False)
            time.sleep(.02)
        raise RuntimeError('No fresh USB camera frame')

    def close(self):
        self.stop.set()
        self.thread.join(3)
        self.cap.release()

