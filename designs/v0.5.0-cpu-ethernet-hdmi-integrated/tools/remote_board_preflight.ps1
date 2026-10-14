# Run on the shared Windows host. Acquire the existing byte lock without
# waiting, inspect active downloaders/ports, then release it; do not program.
$probePy=@'
import json,msvcrt,subprocess,shutil
from pathlib import Path
from serial.tools import list_ports
lock=Path('E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock')
result={'board_programmed':False,'lock_acquired':False}
with lock.open('r+b') as f:
 f.seek(0)
 try:msvcrt.locking(f.fileno(),msvcrt.LK_NBLCK,1)
 except OSError as e:result['status']='OCCUPIED';result['reason']=str(e)
 else:
  result['lock_acquired']=True
  try:
   q="Get-CimInstance Win32_Process | Where-Object {$_.Name -eq 'cdt_cfg_shell.exe' -or $_.Name -eq 'openocd.exe'} | Select-Object ProcessId,ParentProcessId,Name,CommandLine | ConvertTo-Json -Compress"
   p=subprocess.run(['powershell','-NoProfile','-NonInteractive','-Command',q],capture_output=True,text=True,timeout=15,creationflags=subprocess.CREATE_NO_WINDOW)
   assert p.returncode==0,p.stderr
   result['downloaders']=json.loads(p.stdout) if p.stdout.strip() else []
   result['ports']=[{'device':x.device,'description':x.description,'vid':x.vid,'pid':x.pid,'serial_number':x.serial_number} for x in list_ports.comports()]
   result['free_bytes_E']=shutil.disk_usage('E:/').free
   result['config_shell_exists']=Path('D:/pango/PDS_2025.2-ads/bin/cdt_cfg_shell.exe').is_file()
   result['status']='DOWNLOADER_ACTIVE' if result['downloaders'] else 'LOCK_FREE_AT_CHECK'
  finally:
   f.seek(0);msvcrt.locking(f.fileno(),msvcrt.LK_UNLCK,1)
   result['lock_released']=True
print(json.dumps(result))
'@
$probePy | py -3 -
exit $LASTEXITCODE
