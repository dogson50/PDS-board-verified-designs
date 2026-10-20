"""Native 1080p camera preview; windowed by default, never topmost."""
from pathlib import Path
import ctypes as c
import datetime as dt
import json
import time
import cv2
import argparse
import os
import msvcrt
from query_display_paths import query
from passive_camera_window import CameraWindow

ROOT=Path(__file__).resolve().parent
STATUS=ROOT/'hdmi_camera_status.json'
STOP=ROOT/'hdmi_camera.stop'

def status(data):
    data['updated']=dt.datetime.now().astimezone().isoformat()
    temp=STATUS.with_suffix('.tmp')
    temp.write_text(json.dumps(data,indent=2),encoding='utf-8');temp.replace(STATUS)

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--fullscreen-secondary',action='store_true',
        help='Fullscreen only when the FPGA output is a separate, non-primary display')
    ap.add_argument('--camera-index',type=int,default=0)
    ap.add_argument('--monitor-name',default='PDS1080P')
    ap.add_argument('--display',help='Exact Windows source name, for example \\\\.\\DISPLAY2')
    ap.add_argument('--fps',type=int,default=30)
    ap.add_argument('--run-id',default='manual')
    args=ap.parse_args()
    if args.camera_index < 0 or not 1 <= args.fps <= 60: ap.error('Invalid camera index/FPS')
    lock=(ROOT/'hdmi_camera.lock').open('a+b')
    if lock.tell()==0: lock.write(b'0');lock.flush()
    lock.seek(0)
    try: msvcrt.locking(lock.fileno(),msvcrt.LK_NBLCK,1)
    except OSError:
        lock.close();raise SystemExit('This package camera is already running')
    cap=None; window=None
    cv2.setNumThreads(2)
    c.WinDLL('user32').SetProcessDpiAwarenessContext(c.c_void_p(-4))
    start=time.monotonic(); frames=0
    try:
        if STOP.exists():
            status(dict(state='STOPPED',frames=0,reason='stop marker present'))
            return
        paths=query()['paths']
        matches=[p for p in paths if (p['source_name']==args.display if args.display else p['monitor_name']==args.monitor_name)]
        if len(matches)!=1: raise RuntimeError('HDMI receiver display is absent or ambiguous')
        target=matches[0]; signal=target.get('signal',{})
        if signal.get('active')!=(1920,1080) or signal.get('pixel_rate')!=148500000:
            raise RuntimeError('HDMI active signal must be 1080p60 before camera preview')
        if args.fullscreen_secondary and (len(paths)<2 or target['desktop_position']==(0,0)):
            raise RuntimeError('An independent primary work screen is required')
        status(dict(state='STARTING',pid=os.getpid(),run_id=args.run_id,frames=0))
        cap=cv2.VideoCapture(args.camera_index,cv2.CAP_DSHOW)
        cap.set(cv2.CAP_PROP_FRAME_WIDTH,1920);cap.set(cv2.CAP_PROP_FRAME_HEIGHT,1080)
        cap.set(cv2.CAP_PROP_FPS,args.fps)
        # DirectShow resets FOURCC when FPS is set. MJPG MUST be applied last.
        cap.set(cv2.CAP_PROP_FOURCC,cv2.VideoWriter_fourcc(*'MJPG'))
        if not cap.isOpened(): raise RuntimeError('camera open failed')
        code=int(cap.get(cv2.CAP_PROP_FOURCC))
        fourcc=''.join(chr((code>>(8*i))&255) for i in range(4))
        if fourcc!='MJPG':raise RuntimeError(f'Camera negotiated {fourcc}, expected MJPG')
        x,y=target['desktop_position']
        if args.fullscreen_secondary:
            if (x,y)==(0,0):
                raise RuntimeError('Refusing fullscreen on the primary work display')
            window=CameraWindow(x,y,1920,1080)
        else:
            window=CameraWindow(x+80,y+80,960,540)
        last=time.monotonic(); last_frames=0; actual_fps=0.0
        read_seconds=0.0; render_seconds=0.0
        while not STOP.exists() and not window.closed:
            t=time.monotonic()
            ok,frame=cap.read()
            read_seconds+=time.monotonic()-t
            if not ok: raise RuntimeError('camera read failed')
            frames+=1; h,w=frame.shape[:2]
            if (w,h)!=(1920,1080):
                raise RuntimeError(f'Camera negotiated {w}x{h}, expected native 1920x1080')
            t=time.monotonic()
            cv2.putText(frame,f'HDMI 1080p60 | CAMERA {w}x{h} {actual_fps:.1f}fps | FRAME {frames}',
                (30,45),cv2.FONT_HERSHEY_SIMPLEX,0.8,(0,255,0),2)
            window.show(frame)
            render_seconds+=time.monotonic()-t
            now=time.monotonic()
            if now-last>=2:
                actual_fps=(frames-last_frames)/(now-last)
                if args.fullscreen_secondary:
                    current=query().get('paths',[])
                    outputs=[p for p in current if p['monitor_device_path']==target['monitor_device_path']]
                    if (len(current)<2 or len(outputs)!=1
                            or outputs[0].get('desktop_position')!=target['desktop_position']
                            or outputs[0].get('signal')!=target['signal']
                            or not any(p.get('desktop_position')==(0,0)
                                       and p['source_name']!=target['source_name'] for p in current)):
                        raise RuntimeError('Work/FPGA display layout changed; stopping fullscreen preview')
                status(dict(state='RUNNING',frames=frames,elapsed_s=now-start,
                    pid=os.getpid(),run_id=args.run_id,camera_index=args.camera_index,
                    capture_size=[w,h],target=target,saved_video_frames=0,
                    fullscreen=args.fullscreen_secondary,topmost=False,noactivate=True,
                    capture_fourcc=fourcc,measured_fps=actual_fps,
                    average_read_ms=1000*read_seconds/max(1,frames-last_frames),
                    average_render_ms=1000*render_seconds/max(1,frames-last_frames),
                    foreground_before=window.foreground_before,foreground_after=window.foreground_after))
                last=now;last_frames=frames;read_seconds=0.0;render_seconds=0.0
        status(dict(state='STOPPED',frames=frames,pid=os.getpid(),run_id=args.run_id))
    except Exception as exc:
        status(dict(state='ERROR',frames=frames,error=repr(exc),pid=os.getpid(),run_id=args.run_id))
        raise
    finally:
        if cap is not None: cap.release()
        if window is not None:window.close()
        lock.seek(0);msvcrt.locking(lock.fileno(),msvcrt.LK_UNLCK,1);lock.close()

if __name__=='__main__': main()
