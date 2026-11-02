"""Firmware-only, one-shot cold video DDR diagnostic on the retained RC2."""
from datetime import datetime
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import time

FIRMWARE_HEX = ''
FIRMWARE_SHA = ''
OUT=Path('C:/Users/xj_desktop/rc2_video_snapshot_20261102_r1')
PACKAGE=Path('C:/Users/xj_desktop/c10_rc2_first_board_20261102')
sys.path.insert(0,str(PACKAGE/'tools'))
import board_access_guard as guard
import uart_download as uart
import serial
from serial.tools import list_ports

OUT.mkdir(exist_ok=False)
image=bytes.fromhex(FIRMWARE_HEX)
assert image and hashlib.sha256(image).hexdigest()==FIRMWARE_SHA
(OUT/'probe.bin').write_bytes(image)
row=dict(status='STARTED',at=datetime.now().astimezone().isoformat(),firmware_sha256=FIRMWARE_SHA,
         fpga_reconfigured=False,fpga_reset=False,video_ddr_written=False,network_sent=False,
         flash_written=False,sd_written=False,shared_lock_acquired=False,shared_lock_released=False)
try:
 with guard.exclusive():
  row['shared_lock_acquired']=True
  peers=subprocess.run(['powershell','-NoProfile','-NonInteractive','-Command',
   "Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'cdt_js|cdt_cfg_shell|openocd|native_winsock|putty|teraterm'} | Select-Object ProcessId,Name,CommandLine | ConvertTo-Json"],
   capture_output=True,text=True,timeout=20,creationflags=subprocess.CREATE_NO_WINDOW)
  assert peers.returncode==0 and not peers.stdout.strip(),'Other board client: '+peers.stdout+peers.stderr
  ports=[p for p in list_ports.comports() if p.device=='COM7' and p.vid==0x10c4 and p.pid==0xea60 and p.serial_number=='0001']
  assert len(ports)==1,'COM7 identity mismatch'
  original=uart.transact
  def once(*args,**kwargs):kwargs['retries']=1;return original(*args,**kwargs)
  uart.transact=once
  port=serial.Serial(port=None,baudrate=921600,timeout=.05,write_timeout=2,
                    bytesize=8,parity='N',stopbits=1,xonxoff=False,rtscts=False,dsrdtr=False)
  port.port='COM7';port.dtr=False;port.rts=False
  capture=bytearray()
  with port:
   row['download']=uart.download_image(port,image,address=0x2000,chunk=256)
   deadline=time.monotonic()+10
   while time.monotonic()<deadline:
    capture.extend(port.read(port.in_waiting or 1))
    if b'RC2_VIDEO_DDR_SNAPSHOT_DONE' in capture:
     capture.extend(port.read_until(b'\n'));break
    if b'TRAP' in capture or b'FAIL' in capture:break
  (OUT/'snapshot.uart').write_bytes(capture)
  text=capture.decode('ascii',errors='replace');print(text,flush=True)
  match=re.search(r'RC2_VIDEO_DDR_SNAPSHOT_DONE total=00000048 matches=([0-9a-f]{8})\r\n',text)
  assert match and text.count('BUF=')==9 and 'TRAP' not in text and 'FAIL' not in text,'Incomplete diagnostic'
  row.update(status='COMPLETED_READ_ONLY_SNAPSHOT_NOT_VIDEO_PASS',matches=int(match.group(1),16),total=72,uart=text)
 row['shared_lock_released']=True
except Exception as exc:
 row.update(status='FAIL_STOP_NO_RETRY',error=type(exc).__name__+': '+str(exc))
finally:
 if row['shared_lock_acquired']:row['shared_lock_released']=True
 row['ended_at']=datetime.now().astimezone().isoformat()
 row['files']=[dict(path=p.name,bytes=p.stat().st_size,sha256=hashlib.sha256(p.read_bytes()).hexdigest())
               for p in sorted(OUT.iterdir()) if p.is_file()]
 (OUT/'RESULT.json').write_text(json.dumps(row,indent=2)+'\n',encoding='utf-8')
 print(json.dumps(row,indent=2),flush=True)
raise SystemExit(0 if row['status'].startswith('COMPLETED_') else 1)
