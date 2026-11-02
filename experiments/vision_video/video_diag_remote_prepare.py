"""Create a fresh authorized staging directory; enumerate devices without opening them."""
import json
from pathlib import Path
import socket
import subprocess
from serial.tools import list_ports

root = Path('C:/Users/xj_desktop/c10_video_diag_authorized_20261102_r1')
assert not root.exists(), 'Fresh staging path required; never overwrite a prior session'
query = r"""
Get-PnpDevice -PresentOnly |
Where-Object {$_.FriendlyName -match 'CP210|FTDI|USB Cable|USB Serial|Pango'} |
Select-Object Status,Class,FriendlyName,InstanceId | ConvertTo-Json -Depth 3
"""
result = subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-Command', query],
                        capture_output=True, text=True, timeout=20,
                        creationflags=subprocess.CREATE_NO_WINDOW)
assert result.returncode == 0, result.stderr
ports = [dict(device=p.device, vid=p.vid, pid=p.pid, serial=p.serial_number)
         for p in list_ports.comports()]
assert any(p == dict(device='COM7', vid=0x10c4, pid=0xea60, serial='0001') for p in ports)
root.mkdir()
print(json.dumps(dict(host=socket.gethostname(), staging=str(root), ports=ports,
                      pnp=json.loads(result.stdout), hardware_opened=False,
                      safety_basis='Same previously accepted powered board/session; no reported voltage or accessory changes; expected unique PG2L200H checked by qualified runner'), indent=2))
