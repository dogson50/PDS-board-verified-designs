"""Create a fresh three-frame staging folder and enumerate, never open, devices."""
import json
from pathlib import Path
import socket
from serial.tools import list_ports

root = Path('C:/Users/xj_desktop/c10_video_three_frame_20261102_r1')
assert not root.exists(), 'Never overwrite a prior board session'
ports = [dict(device=p.device, vid=p.vid, pid=p.pid, serial=p.serial_number)
         for p in list_ports.comports()]
assert dict(device='COM7', vid=0x10c4, pid=0xea60, serial='0001') in ports
root.mkdir()
print(json.dumps(dict(host=socket.gethostname(), staging=str(root), ports=ports,
                     hardware_opened=False), indent=2))
