"""Authorized remote JTAG scan and passive UART capture; no reset/program commands."""
import hashlib
import json
from pathlib import Path
import re
import socket
import subprocess
import sys
import time
from datetime import datetime


ROOT = Path('C:/Users/xj_desktop/d750_v06_runtime_20261022')
TOOLS = ROOT / 'designs/v0.5.0-d750-lcd-touch-freertos-o3/tools'
BIN = Path('D:/pango/PDS_2025.2-ads/bin')
OUT = Path('C:/Users/xj_desktop/v1_health_scan_20261102_r1')
OUT.mkdir(exist_ok=False)
sys.path.insert(0, str(TOOLS))
import board_access_guard as guard
import serial
from serial.tools import list_ports


def ready():
    try:
        with socket.create_connection(('127.0.0.1', 65420), timeout=.5):
            return True
    except OSError:
        return False


row = {'started_at': datetime.now().astimezone().isoformat(), 'status': 'STARTED',
       'shared_lock_acquired': False, 'shared_lock_released': False,
       'jtag_scan': False, 'programmed': False, 'reset': False, 'uart_open': False,
       'flash_written': False, 'sd_written': False, 'out': str(OUT)}
server = None
try:
    assert str(guard.LOCK.resolve()).lower() == str(Path(
        'E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock').resolve()).lower()
    assert hashlib.sha256((TOOLS / 'board_access_guard.py').read_bytes()).hexdigest() == \
        '5ecef4d5887dc6c345d7b0a3970a00fdb618d6ddb1a2a04e459a4beb0e7585fe'
    with guard.exclusive():
        row['shared_lock_acquired'] = True
        print('HEALTH_REAL_BYTE_LOCK_ACQUIRED', flush=True)
        assert not ready(), 'Unknown existing Pango configuration service; no scan started'
        ports = [p for p in list_ports.comports()
                 if p.vid == 0x10c4 and p.pid == 0xea60 and p.serial_number == '0001']
        assert len(ports) == 1 and ports[0].device == 'COM7', 'Unexpected CP210x identity/port'
        with (OUT / 'server.stdout').open('wb') as out, (OUT / 'server.stderr').open('wb') as err:
            server = subprocess.Popen([str(BIN / 'cdt_js.exe'), '-port', '65420', '-work_dir', str(OUT)],
                                      stdout=out, stderr=err, creationflags=subprocess.CREATE_NO_WINDOW)
            row['own_server_pid'] = server.pid
            deadline = time.monotonic() + 10
            while not ready() and time.monotonic() < deadline:
                assert server.poll() is None, 'Own configuration server exited'
                time.sleep(.1)
            assert ready(), 'Own configuration server did not become ready'
            script = OUT / 'scan.tcl'
            script.write_text('set rc [catch {\ncfg_connect -ip 127.0.0.1 -port 65420\n'
                              'cfg_scan_chain\n} err]\ncatch {cfg_disconnect}\n'
                              'if {$rc != 0} {puts stderr $err;exit 1}\n'
                              'puts HEALTH_SCAN_COMPLETE\nflush stdout\nexit 0\n', encoding='utf-8')
            with (OUT / 'scan.log').open('wb') as log:
                result = subprocess.run([str(BIN / 'cdt_cfg_shell.exe'), '-file', str(script),
                                         '-work_dir', str(OUT)], stdin=subprocess.DEVNULL,
                                        stdout=log, stderr=subprocess.STDOUT, timeout=120,
                                        creationflags=subprocess.CREATE_NO_WINDOW)
            text = (OUT / 'scan.log').read_text(encoding='utf-8', errors='replace')
            row.update(jtag_scan=True, scan_exit_code=result.returncode,
                       scanned_devices=re.findall(r'(?m)^(PG[A-Z0-9]+)\s*$', text),
                       done_bit_1=bool(re.search(r'(?:The done bit is|configure situation \(done bit\):)\s*1\b', text, re.I)))
            print(text, flush=True)
            assert result.returncode == 0 and 'HEALTH_SCAN_COMPLETE' in text, 'JTAG scan failed'
            assert row['scanned_devices'] == ['PG2L200H'], 'Unexpected JTAG device; stop before programming'
            port = serial.Serial(port=None, baudrate=921600, timeout=.05, write_timeout=1)
            port.dtr, port.rts, port.port = False, False, 'COM7'
            capture = bytearray()
            with port:
                row['uart_open'] = True
                print('HEALTH_COM7_EXCLUSIVE_OPEN_PASSIVE_ONLY', flush=True)
                deadline = time.monotonic() + 3
                while time.monotonic() < deadline:
                    capture.extend(port.read(port.in_waiting or 1))
            (OUT / 'current_passive.uart').write_bytes(capture)
            row.update(passive_uart_bytes=len(capture), uart_written_bytes=0,
                       passive_uart_preview=bytes(capture[:1024]).decode('ascii', errors='replace'))
            print('PASSIVE_UART_BYTES', len(capture), repr(bytes(capture[:512])), flush=True)
            row['status'] = 'PASS_SCAN_AND_COM7_EXCLUSIVE_OPEN_NO_RECONFIGURATION'
    row['shared_lock_released'] = True
except Exception as exc:
    row.update(status='FAIL_STOP_NO_RETRY', error=type(exc).__name__ + ': ' + str(exc))
finally:
    if server is not None:
        server.terminate()
        try:
            server.wait(timeout=5)
        except subprocess.TimeoutExpired:
            server.kill()
            server.wait(timeout=5)
        row['own_server_stopped'] = True
    if row['shared_lock_acquired']:
        row['shared_lock_released'] = True
    row['ended_at'] = datetime.now().astimezone().isoformat()
    (OUT / 'RESULT.json').write_text(json.dumps(row, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(row), flush=True)
raise SystemExit(0 if row['status'].startswith('PASS_') else 1)
