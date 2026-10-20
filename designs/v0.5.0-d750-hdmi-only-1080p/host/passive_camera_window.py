"""Borderless GDI video surface that never activates or captures input."""
import ctypes as c
from ctypes import wintypes as w

TITLE = 'FPGA HDMI Camera'
u = c.WinDLL('user32', use_last_error=True)
g = c.WinDLL('gdi32', use_last_error=True)
k = c.WinDLL('kernel32', use_last_error=True)
PROC = c.WINFUNCTYPE(c.c_ssize_t, w.HWND, w.UINT, w.WPARAM, w.LPARAM)


class WNDCLASS(c.Structure):
    _fields_ = [('style',w.UINT),('proc',PROC),('cls_extra',c.c_int),('wnd_extra',c.c_int),
               ('instance',w.HINSTANCE),('icon',w.HICON),('cursor',w.HANDLE),
               ('brush',w.HBRUSH),('menu',w.LPCWSTR),('name',w.LPCWSTR)]


class BITMAPINFOHEADER(c.Structure):
    _fields_ = [('size',w.DWORD),('width',w.LONG),('height',w.LONG),('planes',w.WORD),
               ('bits',w.WORD),('compression',w.DWORD),('image_size',w.DWORD),
               ('xppm',w.LONG),('yppm',w.LONG),('used',w.DWORD),('important',w.DWORD)]


u.DefWindowProcW.argtypes=[w.HWND,w.UINT,w.WPARAM,w.LPARAM]
u.DefWindowProcW.restype=c.c_ssize_t
u.RegisterClassW.argtypes=[c.POINTER(WNDCLASS)]
u.CreateWindowExW.argtypes=[w.DWORD,w.LPCWSTR,w.LPCWSTR,w.DWORD,c.c_int,c.c_int,c.c_int,c.c_int,
                          w.HWND,w.HMENU,w.HINSTANCE,c.c_void_p]
u.CreateWindowExW.restype=w.HWND
u.ShowWindow.argtypes=[w.HWND,c.c_int]
u.DestroyWindow.argtypes=[w.HWND]
u.GetDC.argtypes=[w.HWND];u.GetDC.restype=w.HDC
u.ReleaseDC.argtypes=[w.HWND,w.HDC]
u.PeekMessageW.argtypes=[c.POINTER(w.MSG),w.HWND,w.UINT,w.UINT,w.UINT]
u.TranslateMessage.argtypes=[c.POINTER(w.MSG)]
u.DispatchMessageW.argtypes=[c.POINTER(w.MSG)];u.DispatchMessageW.restype=c.c_ssize_t
u.ValidateRect.argtypes=[w.HWND,c.POINTER(w.RECT)]
u.GetForegroundWindow.restype=w.HWND
k.GetModuleHandleW.argtypes=[w.LPCWSTR];k.GetModuleHandleW.restype=w.HMODULE
g.StretchDIBits.argtypes=[w.HDC,c.c_int,c.c_int,c.c_int,c.c_int,c.c_int,c.c_int,c.c_int,c.c_int,
                         c.c_void_p,c.POINTER(BITMAPINFOHEADER),w.UINT,w.DWORD]
g.StretchDIBits.restype=c.c_int


class CameraWindow:
    def __init__(self, x, y, width, height):
        self.width,self.height=width,height
        self.closed=False;self.frame=None
        self.foreground_before=u.GetForegroundWindow()
        self._proc=PROC(self._dispatch)
        self.instance=k.GetModuleHandleW(None)
        self.class_name='PDS_PassiveCameraWindow'
        wc=WNDCLASS();wc.proc=self._proc;wc.instance=self.instance;wc.name=self.class_name
        if not u.RegisterClassW(c.byref(wc)):
            raise c.WinError(c.get_last_error())
        # WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW; no TOPMOST, fullscreen API or capture.
        self.hwnd=u.CreateWindowExW(0x08000080,self.class_name,TITLE,0x80000000,
            x,y,width,height,None,None,self.instance,None)
        if not self.hwnd:raise c.WinError(c.get_last_error())
        u.ShowWindow(self.hwnd,4)  # SW_SHOWNOACTIVATE
        self.foreground_after=u.GetForegroundWindow()

    def _dispatch(self, hwnd, message, wp, lp):
        if message==0x21: return 3  # WM_MOUSEACTIVATE -> MA_NOACTIVATE
        if message==0x0F:  # WM_PAINT
            if self.frame is not None:self._paint(hwnd)
            u.ValidateRect(hwnd,None)
            return 0
        if message==0x14:return 1  # background is overwritten by the next frame
        if message==0x10:
            u.DestroyWindow(hwnd);return 0
        if message==0x02:self.closed=True;return 0
        return u.DefWindowProcW(hwnd,message,wp,lp)

    def _paint(self, hwnd):
        h,wid=self.frame.shape[:2]
        header=BITMAPINFOHEADER(c.sizeof(BITMAPINFOHEADER),wid,-h,1,24,0,self.frame.nbytes,0,0,0,0)
        dc=u.GetDC(hwnd)
        try:
            return g.StretchDIBits(dc,0,0,self.width,self.height,0,0,wid,h,
                self.frame.ctypes.data,c.byref(header),0,0x00CC0020)
        finally:u.ReleaseDC(hwnd,dc)

    def show(self, frame):
        if not frame.flags['C_CONTIGUOUS'] or frame.shape[1]*3%4:
            raise RuntimeError('GDI renderer requires contiguous BGR with aligned scanlines')
        self.frame=frame
        rows=self._paint(self.hwnd)
        if rows in (0,-1):raise RuntimeError('GDI frame presentation failed')
        msg=w.MSG()
        while u.PeekMessageW(c.byref(msg),None,0,0,1):
            u.TranslateMessage(c.byref(msg));u.DispatchMessageW(c.byref(msg))

    def close(self):
        if not self.closed:u.DestroyWindow(self.hwnd)
        self.frame=None
