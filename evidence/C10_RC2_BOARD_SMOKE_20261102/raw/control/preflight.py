import json
import os
from pathlib import Path
import socket
import subprocess
from datetime import datetime
from serial.tools import list_ports

query = r"""
Get-CimInstance Win32_Process |
Where-Object {$_.Name -match 'pds|cdt|python|openocd|putty|teraterm|serial|jtagserver'} |
Select-Object ProcessId,ParentProcessId,Name,CommandLine | ConvertTo-Json -Depth 3
"""
run = subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-Command', query],
                     capture_output=True, text=True, timeout=20,
                     creationflags=subprocess.CREATE_NO_WINDOW)
assert run.returncode == 0, run.stderr
try:
    with socket.create_connection(('127.0.0.1', 65420), timeout=.5):
        service = True
except OSError:
    service = False
ports = [dict(device=p.device, vid=p.vid, pid=p.pid, serial=p.serial_number)
         for p in list_ports.comports()]
row = dict(time=datetime.now().astimezone().isoformat(), host=socket.gethostname(),
           account=os.environ.get('USERNAME'), processes=json.loads(run.stdout or '[]'),
           config_service_active=service, serial_ports=ports,
           package_exists=Path('C:/Users/xj_desktop/c10_rc2_first_board_20261102').exists(),
           zip_exists=Path('C:/Users/xj_desktop/c10_rc2_first_board_20261102.zip').exists(),
           output_exists=Path('C:/Users/xj_desktop/v1_health_20261102_morning_r1').exists(),
           lock_exists=Path('E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock').is_file(),
           hardware_accessed=False)
print(json.dumps(row, indent=2), flush=True)
assert not service, 'Unknown configuration service is active; stop'
processes = row['processes']
if isinstance(processes, dict):
    processes = [processes]
assert not any(p['Name'].lower() in ['cdt_js.exe', 'cdt_cfg_shell.exe', 'openocd.exe']
               for p in processes), 'Active JTAG process; stop'
assert not row['package_exists'] and not row['zip_exists'] and not row['output_exists'], 'Fresh paths required'
assert row['lock_exists'], 'Original cooperative lock missing'
assert any(p['device'] == 'COM7' and p['vid'] == 0x10c4 and p['pid'] == 0xea60
           and p['serial'] == '0001' for p in ports), 'Unexpected UART identity'
