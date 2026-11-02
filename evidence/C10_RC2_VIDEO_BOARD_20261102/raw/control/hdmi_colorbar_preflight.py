"""Read-only remote check for the existing RC2 CAM0-to-HDMI colorbar path."""
import hashlib
import json
from pathlib import Path
import socket
import subprocess
import sys

ROOT = Path('C:/Users/xj_desktop/d750_v06_runtime_20261022')
TOOLS = ROOT / 'designs/v0.5.0-d750-lcd-touch-freertos-o3/tools'
HOST = ROOT / 'designs/v0.6.0-d750-175-camera-touch-integration/host'
TRANSPORT = ROOT / 'designs/v0.2.0-r0-ethernet-camera-720p/tools'
sys.path[:0] = [str(TOOLS), str(HOST)]
import board_access_guard as guard
from board_link_v06 import require_board_link

query = r"""
Get-CimInstance Win32_Process |
Where-Object {$_.Name -match 'cdt|pds|python|sender|openocd|putty|teraterm'} |
Select-Object ProcessId,ParentProcessId,Name,CommandLine | ConvertTo-Json -Depth 3
"""
run = subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-Command', query],
                     capture_output=True, text=True, timeout=20,
                     creationflags=subprocess.CREATE_NO_WINDOW)
assert run.returncode == 0, run.stderr
row = {'host': socket.gethostname(), 'processes': json.loads(run.stdout or '[]'),
       'hardware_accessed': False, 'network_modified': False}
print(json.dumps(row), flush=True)
with guard.exclusive():
    row['real_byte_lock'] = 'ACQUIRED_AND_RELEASED_NO_DEVICE_ACCESS'
    row['link'] = require_board_link('169.254.188.46', '169.254.82.2', 'A4-0C-66-16-EE-E1')
    row['files'] = []
    for path in [TRANSPORT / 'native_winsock_wirepaced_v2_sender.exe',
                 TRANSPORT / 'native_winsock_wirepaced_v2_sender.exe.build.json',
                 TRANSPORT / 'pc_video_sender_a092.py']:
        row['files'].append({'path': str(path), 'exists': path.is_file(),
                             'sha256': hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None})
    row['native_related'] = [str(p) for p in TRANSPORT.glob('*wirepaced*')]
print(json.dumps(row, indent=2), flush=True)
