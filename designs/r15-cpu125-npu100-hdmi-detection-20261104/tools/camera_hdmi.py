"""Local camera to the board's observed 720p Windows HDMI desktop."""
import argparse
import ctypes as ct
from ctypes import wintypes as wt
import json
import os
from pathlib import Path
import time


class DisplayDevice(ct.Structure):
    _fields_ = [('cb', wt.DWORD), ('DeviceName', wt.WCHAR * 32),
                ('DeviceString', wt.WCHAR * 128), ('StateFlags', wt.DWORD),
                ('DeviceID', wt.WCHAR * 128), ('DeviceKey', wt.WCHAR * 128)]


class DevMode(ct.Structure):
    _fields_ = [('device', wt.WCHAR * 32), ('spec', wt.WORD), ('driver', wt.WORD),
                ('size', wt.WORD), ('extra', wt.WORD), ('fields', wt.DWORD),
                ('x', wt.LONG), ('y', wt.LONG), ('orientation', wt.DWORD),
                ('fixed', wt.DWORD), ('color', wt.SHORT), ('duplex', wt.SHORT),
                ('yres', wt.SHORT), ('tt', wt.SHORT), ('collate', wt.SHORT),
                ('form', wt.WCHAR * 32), ('pixels', wt.WORD), ('bpp', wt.DWORD),
                ('width', wt.DWORD), ('height', wt.DWORD), ('flags', wt.DWORD),
                ('hz', wt.DWORD), ('icm', wt.DWORD), ('intent', wt.DWORD),
                ('media', wt.DWORD), ('dither', wt.DWORD), ('reserved1', wt.DWORD),
                ('reserved2', wt.DWORD), ('panx', wt.DWORD), ('pany', wt.DWORD)]


def displays():
    rows = []
    for i in range(16):
        device = DisplayDevice()
        device.cb = ct.sizeof(device)
        if not ct.windll.user32.EnumDisplayDevicesW(None, i, ct.byref(device), 0):
            break
        if not device.StateFlags & 1:
            continue
        mode = DevMode()
        mode.size = ct.sizeof(mode)
        assert ct.windll.user32.EnumDisplaySettingsExW(device.DeviceName, -1, ct.byref(mode), 0)
        monitor = DisplayDevice()
        monitor.cb = ct.sizeof(monitor)
        ct.windll.user32.EnumDisplayDevicesW(device.DeviceName, 0, ct.byref(monitor), 0)
        rows.append(dict(device=device.DeviceName, adapter=device.DeviceString,
                         monitor=monitor.DeviceString, monitor_id=monitor.DeviceID,
                         primary=bool(device.StateFlags & 4), x=mode.x, y=mode.y,
                         width=mode.width, height=mode.height, hz=mode.hz, bpp=mode.bpp))
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['list', 'run'])
    parser.add_argument('--device', default=r'\\.\DISPLAY2')
    parser.add_argument('--output', type=Path)
    parser.add_argument('--image', type=Path)
    parser.add_argument('--seconds', type=float, default=0)
    args = parser.parse_args()
    ct.windll.user32.SetProcessDPIAware()
    rows = displays()
    if args.action == 'list':
        print(json.dumps(rows, indent=2))
        return
    targets = [r for r in rows if r['device'] == args.device]
    assert len(targets) == 1, rows
    target = targets[0]
    assert (target['width'], target['height'], target['hz']) == (1280, 720, 60), target
    assert not target['primary'], 'Refuse to cover primary work display'
    assert args.output is not None
    args.output.mkdir(exist_ok=False)
    import cv2
    cv2.setNumThreads(2)
    cap = None
    state = dict(status='STARTING', pid=os.getpid(), display=target, all_displays=rows,
                 route='USB camera -> PC HDMI -> board HDMI IN', host_inference=False,
                 host_overlay=False, frames=0, started_unix=time.time())
    try:
        if args.image:
            image = cv2.imread(str(args.image))
            assert image is not None and image.shape[:2] == (720, 1280)
            state['image'] = str(args.image.resolve())
        else:
            cap = cv2.VideoCapture(0, cv2.CAP_DSHOW)
            assert cap.isOpened(), 'Camera 0 is unavailable'
            cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*'MJPG'))
            cap.set(cv2.CAP_PROP_FRAME_WIDTH, 1280)
            cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 720)
            cap.set(cv2.CAP_PROP_FPS, 30)
            state['camera'] = dict(index=0, backend=cap.getBackendName(),
                                   width=cap.get(cv2.CAP_PROP_FRAME_WIDTH),
                                   height=cap.get(cv2.CAP_PROP_FRAME_HEIGHT),
                                   fps=cap.get(cv2.CAP_PROP_FPS))
        name = 'R15 HDMI Camera Source'
        cv2.namedWindow(name, cv2.WINDOW_NORMAL | cv2.WINDOW_GUI_NORMAL)
        cv2.moveWindow(name, target['x'], target['y'])
        cv2.resizeWindow(name, 1280, 720)
        cv2.setWindowProperty(name, cv2.WND_PROP_FULLSCREEN, cv2.WINDOW_FULLSCREEN)
        start = last = time.monotonic()
        while not (args.output / 'STOP').exists():
            if args.seconds and time.monotonic() - start >= args.seconds:
                break
            if cap:
                ok, image = cap.read()
                assert ok and image is not None, 'Camera frame capture failed'
                if image.shape[:2] != (720, 1280):
                    image = cv2.resize(image, (1280, 720), interpolation=cv2.INTER_AREA)
            cv2.imshow(name, image)
            if cv2.waitKey(1 if cap else 16) & 255 == 27:
                break
            state['frames'] += 1
            if state['frames'] == 1:
                cv2.imwrite(str(args.output / 'first_source_frame.png'), image)
            if time.monotonic() - last >= 2:
                state.update(status='RUNNING', elapsed_seconds=time.monotonic() - start,
                             capture_fps=state['frames'] / (time.monotonic() - start),
                             updated_unix=time.time(), window_rect=list(cv2.getWindowImageRect(name)))
                (args.output / 'LIVE.json').write_text(json.dumps(state, indent=2) + '\n', encoding='utf-8')
                last = time.monotonic()
        state['status'] = 'STOPPED'
    except Exception as exc:
        state.update(status='FAIL', error=repr(exc))
        raise
    finally:
        if cap:
            cap.release()
        cv2.destroyAllWindows()
        state['ended_unix'] = time.time()
        (args.output / 'RESULT.json').write_text(json.dumps(state, indent=2) + '\n', encoding='utf-8')


if __name__ == '__main__':
    main()
