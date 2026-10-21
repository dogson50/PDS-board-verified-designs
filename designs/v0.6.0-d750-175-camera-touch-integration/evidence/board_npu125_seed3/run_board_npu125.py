"""Remote Windows: guarded volatile r12 programming and passive boot capture."""
from pathlib import Path
import hashlib
import json
import msvcrt
import re
import socket
import subprocess
import threading
import time
import serial
from serial.tools import list_ports

ROOT = Path(__file__).resolve().parent
BIT = ROOT / 'candidate.sbit'
EXPECTED_SHA256 = '305a095d3ea098e5c8c63ab4cb668b358bdae67ac1af2c386a728700d7de115d'
LOCK = Path('E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock')
BIN = Path('D:/pango/PDS_2025.2-ads/bin')
OUT = ROOT / 'board_smoke'

def listening():
    try:
        with socket.create_connection(('127.0.0.1', 65420), timeout=1): return True
    except OSError: return False

def downloaders():
    query = "Get-CimInstance Win32_Process | Where-Object {$_.Name -eq 'cdt_cfg_shell.exe' -or $_.Name -eq 'openocd.exe'} | Select-Object ProcessId,ParentProcessId,Name | ConvertTo-Json -Compress"
    p = subprocess.run(['powershell','-NoProfile','-NonInteractive','-Command',query], capture_output=True, text=True, timeout=15, creationflags=subprocess.CREATE_NO_WINDOW)
    assert p.returncode == 0, p.stderr
    return json.loads(p.stdout) if p.stdout.strip() else []

def config_script(name, body, timeout):
    tcl = OUT / (name + '.tcl')
    tcl.write_text(body, encoding='ascii')
    p = subprocess.run([str(BIN/'cdt_cfg_shell.exe'), '-file', str(tcl), '-work_dir', str(OUT)], capture_output=True, timeout=timeout, creationflags=subprocess.CREATE_NO_WINDOW)
    raw = p.stdout + p.stderr
    (OUT/(name+'.log')).write_bytes(raw)
    return p.returncode, raw.decode('utf-8', errors='replace')

def main():
    OUT.mkdir(exist_ok=False)
    result = dict(status='PENDING', volatile_only=True, flash_written=False,
                  sd_modified=False, bit_sha256=hashlib.sha256(BIT.read_bytes()).hexdigest(),
                  shared_lock_acquired=False, board_programmed=False,
                  camera_hdmi_fps_pixels='PENDING')
    data = bytearray()
    try:
        assert result['bit_sha256'] == EXPECTED_SHA256, 'Bitstream hash mismatch'
        meta = json.loads((ROOT/'selected_build.json').read_text(encoding='utf-8'))
        assert meta['sha256'] == EXPECTED_SHA256 and meta['timing_status'] == 'PASS'
        ports = [p for p in list_ports.comports() if p.vid == 0x10c4 and p.pid == 0xea60 and p.serial_number == '0001']
        assert len(ports) == 1, 'Expected unique board CP210x UART'
        result['uart_port'] = ports[0].device
        with LOCK.open('r+b') as lock:
            lock.seek(0)
            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
            result['shared_lock_acquired'] = True
            try:
                assert not downloaders(), 'Another JTAG downloader is active'
                port = serial.Serial(port=None, baudrate=921600, timeout=.02, write_timeout=5)
                port.dtr = False; port.rts = False; port.port = ports[0].device
                with port:
                    result['uart_exclusive_open'] = True
                    print('LOCK_AND_UART_ACQUIRED', flush=True)
                    if not listening():
                        with (OUT/'server_stdout.log').open('wb') as so, (OUT/'server_stderr.log').open('wb') as se:
                            server = subprocess.Popen([str(BIN/'cdt_js.exe'), '-port','65420','-work_dir',str(OUT)], stdout=so, stderr=se, creationflags=subprocess.CREATE_NO_WINDOW)
                        result['config_server_started_pid'] = server.pid
                        deadline = time.monotonic()+10
                        while not listening() and time.monotonic()<deadline: time.sleep(.1)
                        assert listening(), 'Configuration service unavailable'
                    code, scan = config_script('scan', 'cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\ncfg_disconnect\nexit 0\n', 30)
                    result['scanned_pango_devices'] = re.findall(r'(?m)^(PG[A-Z0-9]+)\s*$', scan)
                    assert code == 0 and result['scanned_pango_devices'] == ['PG2L200H'], 'Unexpected JTAG chain'
                    print('JTAG_SCAN_PASS', flush=True)
                    stop = threading.Event()
                    def capture():
                        while not stop.is_set(): data.extend(port.read(port.in_waiting or 1))
                    reader = threading.Thread(target=capture)
                    reader.start()
                    try:
                        code, log = config_script('program',
                            'cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\n'
                            'cfg_assign_file -file {'+BIT.as_posix()+'} -device_index 0\n'
                            'cfg_reset_fpga -device_index 0\ncfg_program -device_index 0\n'
                            'cfg_disconnect\nputs "C09_B044_R12_VOLATILE_DONE"\nexit 0\n', 120)
                        result['program_returncode'] = code
                        result['done_bit_1'] = bool(re.search(r'The done bit is\s+1', log, re.I))
                        result['board_programmed'] = code == 0 and result['done_bit_1'] and 'C09_B044_R12_VOLATILE_DONE' in log
                        assert result['board_programmed'], 'Programming/Done verification failed'
                        print('PROGRAM_DONE_1', flush=True)
                        deadline = time.monotonic()+20
                        while time.monotonic()<deadline and b'DDR_APP_PASS' not in data: time.sleep(.05)
                    finally:
                        stop.set(); reader.join(timeout=2)
                    result['boot_ready'] = b'XINGSHU_BOOT_V1 READY' in data
                    result['ddr_app_pass'] = b'DDR_APP_PASS' in data
                    result['status'] = 'BOOT_DDR_SMOKE_PASS' if result['boot_ready'] and result['ddr_app_pass'] else 'PROGRAM_PASS_BOOT_CHECK_PENDING'
            finally:
                lock.seek(0); msvcrt.locking(lock.fileno(), msvcrt.LK_UNLCK, 1)
                result['shared_lock_released'] = True
    except Exception as exc:
        result['status'] = 'FAILED_OR_RESOURCE_BUSY'
        result['error'] = type(exc).__name__ + ': ' + str(exc)
    finally:
        (OUT/'boot.uart').write_bytes(data)
        (OUT/'RESULT.json').write_text(json.dumps(result, indent=2), encoding='utf-8')
        print(json.dumps(result), flush=True)
    return 0 if result['board_programmed'] else 1

if __name__ == '__main__':
    raise SystemExit(main())


