import hashlib
import json
import msvcrt
import os
from pathlib import Path
import socket
import subprocess
from datetime import datetime

output = Path('C:/Users/xj_desktop/v1_health_20261102_morning_r1')
result = json.loads((output / 'RESULT.json').read_text(encoding='utf-8'))
assert result['status'] == 'UART_BRINGUP_PASS_NOT_COMPLETE_SOC_ACCEPTANCE'
assert result['done_bit_1'] and result['board_programmed'] and result['shared_lock_released']
assert result['scanned_pango_devices'] == ['PG2L200H']
raw = (output / 'bringup.uart').read_bytes()
required = [b'SOC_BRINGUP_BEGIN', b'DDR_CACHED_RW_PASS bytes=00020000 patterns=2',
            b'DDR_STRESS_PASS bytes=00020000 patterns=2 uncached_address=90020000',
            b'CLK_PROBE_READY']
assert all(marker in raw for marker in required), 'Required original UART marker missing'
try:
    with socket.create_connection(('127.0.0.1', 65420), timeout=.5):
        service = True
except OSError:
    service = False
query = "Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'cdt|openocd|pds'} | Select-Object ProcessId,Name,CommandLine | ConvertTo-Json -Depth 3"
check = subprocess.run(['powershell', '-NoProfile', '-Command', query], capture_output=True,
                       text=True, timeout=20, creationflags=subprocess.CREATE_NO_WINDOW)
assert check.returncode == 0, check.stderr
lock = Path('E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock')
fd = os.open(lock, os.O_RDWR | os.O_BINARY)
try:
    before = os.fstat(fd)
    os.lseek(fd, 0, os.SEEK_SET)
    msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
    msvcrt.locking(fd, msvcrt.LK_UNLCK, 1)
    after = os.fstat(fd)
    assert (before.st_size, before.st_mtime_ns) == (after.st_size, after.st_mtime_ns)
finally:
    os.close(fd)
files = [dict(path=p.relative_to(output).as_posix(), bytes=p.stat().st_size,
              sha256=hashlib.sha256(p.read_bytes()).hexdigest())
         for p in sorted(output.rglob('*')) if p.is_file()]
row = dict(status='PASS_V1_POSTCHECK_NO_ADDITIONAL_BOARD_ACTION',
           recorded_at=datetime.now().astimezone().isoformat(), output=str(output),
           files=files, byte_lock='FREE_AT_POSTCHECK_PROBE_RELEASED_FILE_UNCHANGED',
           config_service_active=service, processes=json.loads(check.stdout or '[]'),
           rollback='NOT_REQUIRED_SUCCESSFUL_AUTHORIZED_V1_DIAGNOSTIC_STATE_RETAINED',
           rc2_programmed=False, uart=raw.decode('ascii', 'replace'))
print(json.dumps(row, indent=2), flush=True)
assert not service, 'Unexpected service remains active; inspect ownership, do not kill'
