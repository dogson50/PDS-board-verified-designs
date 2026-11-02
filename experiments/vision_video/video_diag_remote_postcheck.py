"""Read-only terminal check after the one-shot diagnostic session."""
import importlib.util
import json
from pathlib import Path
import socket
import subprocess

runtime = Path('C:/Users/xj_desktop/c10_rc2_first_board_20261102')
spec = importlib.util.spec_from_file_location('qualified_handoff', runtime / 'board_handoff.py')
hand = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hand)
guard, _, _ = hand.load_runtime()
with guard.exclusive():
    lock = 'ACQUIRED_AND_RELEASED_FREE_NO_DEVICE_ACCESS'
query = r"""
Get-CimInstance Win32_Process |
Where-Object {$_.Name -match 'cdt_js|cdt_cfg_shell|native_winsock|putty|teraterm|pds.exe'} |
Select-Object ProcessId,Name,CommandLine | ConvertTo-Json -Depth 3
"""
processes = subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-Command', query],
                           capture_output=True, text=True, timeout=20,
                           creationflags=subprocess.CREATE_NO_WINDOW)
assert processes.returncode == 0, processes.stderr
try:
    with socket.create_connection(('127.0.0.1', 65420), timeout=.5):
        config_service = True
except OSError:
    config_service = False
print(json.dumps(dict(lock=lock, config_service_active=config_service,
                      processes=json.loads(processes.stdout or '[]'),
                      uart_opened=False, jtag_accessed=False, board_writes=0), indent=2))
