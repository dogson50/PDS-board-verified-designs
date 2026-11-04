"""Source-bound R15 volatile configuration and UART application session."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import sys
import time

import serial
from serial.tools import list_ports

PACKAGE = Path(__file__).resolve().parents[1]
ROOT = PACKAGE / 'build_board'
TOOLS = PACKAGE / 'tools'
BIT = PACKAGE / 'bitstream/colorbar2hdmi_ddr_test.sbit'
BIT_SHA = 'e150dc5b194721b997bbab0928aa8b5768a215725f185b2727ed959d9d293d36'
PDS = Path(os.environ.get('PDS_BIN', 'D:/pango/PDS_2025.2-ads/bin'))
sys.dont_write_bytecode = True
sys.path.insert(0, str(TOOLS))
import board_access_guard
import uart_download


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def listening():
    try:
        with socket.create_connection(('127.0.0.1', 65420), timeout=.5):
            return True
    except OSError:
        return False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['program', 'firmware', 'capture', 'command', 'telemetry'])
    parser.add_argument('--firmware', type=Path)
    parser.add_argument('--command')
    parser.add_argument('--seconds', type=float, default=10)
    parser.add_argument('--label', required=True)
    args = parser.parse_args()
    assert args.label.replace('_', '').isalnum()
    ROOT.mkdir(exist_ok=True)
    out = ROOT / args.label
    out.mkdir(exist_ok=False)
    result = dict(status='STARTED', mode=args.mode, bit_sha256=sha(BIT),
                  flash_written=False, sd_written=False, firmware_downloaded=False,
                  board_programmed=False, resources_released=False)
    server = None

    def configure(name, body):
        marker = 'R15_VOLATILE_' + name.upper() + '_DONE'
        tcl = out / (name + '.tcl')
        tcl.write_text('set rc [catch {\n' + body + '\n} err]\n'
                       'catch {cfg_disconnect}\n'
                       'if {$rc != 0} {puts stderr $err;exit 1}\n'
                       'puts ' + marker + '\nexit 0\n', encoding='ascii')
        proc = subprocess.run([str(PDS / 'cdt_cfg_shell.exe'), '-file', str(tcl),
                               '-work_dir', str(out)], capture_output=True, timeout=120)
        text = (proc.stdout + proc.stderr).decode(errors='replace')
        (out / (name + '.log')).write_text(text, encoding='utf-8')
        print(text[-4500:], flush=True)
        assert proc.returncode == 0 and marker in text, 'JTAG ' + name + ' failed'
        assert 'ERROR:' not in text, 'Native JTAG error'
        return text

    try:
        assert result['bit_sha256'] == BIT_SHA
        ports = [p for p in list_ports.comports() if p.device == 'COM7' and
                 p.vid == 0x10c4 and p.pid == 0xea60 and p.serial_number == '0001']
        assert len(ports) == 1, 'Board UART identity changed'
        with board_access_guard.exclusive() as token:
            result['ownership'] = token
            port = serial.Serial(port=None, baudrate=921600, timeout=.03, write_timeout=5,
                                 xonxoff=False, rtscts=False, dsrdtr=False)
            port.port, port.dtr, port.rts = 'COM7', False, False
            with port:
                if args.mode == 'program':
                    if not listening():
                        with (out / 'server.stdout').open('wb') as so, (out / 'server.stderr').open('wb') as se:
                            server = subprocess.Popen([str(PDS / 'cdt_js.exe'), '-port', '65420',
                                                       '-work_dir', str(out)], stdout=so, stderr=se,
                                                      creationflags=subprocess.CREATE_NO_WINDOW)
                        deadline = time.monotonic() + 15
                        while not listening() and time.monotonic() < deadline:
                            time.sleep(.1)
                        assert listening(), 'JTAG server unavailable'
                    scan = configure('scan', 'cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain')
                    assert 'PG2L200H' in scan, 'Unexpected FPGA chain'
                    configure('program', 'cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\n'
                              'cfg_assign_file -file {' + BIT.as_posix() + '} -device_index 0\n'
                              'cfg_reset_fpga -device_index 0\ncfg_program -device_index 0')
                    result['board_programmed'] = True
                elif args.mode == 'firmware':
                    assert args.firmware and args.firmware.is_file()
                    result.update(firmware=str(args.firmware.resolve()), firmware_sha256=sha(args.firmware))
                    result['download'] = uart_download.download_image(port, args.firmware.read_bytes())
                    result['firmware_downloaded'] = True
                elif args.mode == 'command':
                    assert args.command and args.command.isascii()
                    port.write(args.command.encode('ascii'))
                    port.flush()
                data = bytearray()
                end = time.monotonic() + args.seconds
                next_status = time.monotonic()
                pending = bytearray()
                samples = []
                with (out / 'uart.bin').open('wb') as raw:
                    while time.monotonic() < end:
                        if args.mode == 'telemetry' and time.monotonic() >= next_status:
                            port.write(b's')
                            port.flush()
                            next_status += 1
                        block = port.read(port.in_waiting or 1)
                        if block:
                            raw.write(block)
                            raw.flush()
                            data.extend(block)
                            print(block.decode('ascii', errors='replace'), end='', flush=True)
                            pending.extend(block)
                            while b'\n' in pending:
                                index = pending.index(b'\n') + 1
                                line = bytes(pending[:index]).decode('ascii', errors='replace')
                                del pending[:index]
                                match = re.search(r'R15_STATUS .*video_frames=([0-9a-f]+) video_error=([0-9a-f]+)', line)
                                if match:
                                    samples.append(dict(unix_seconds=time.time(),
                                                        video_frames=int(match[1], 16),
                                                        video_error=int(match[2], 16)))
                (out / 'uart.txt').write_text(data.decode('ascii', errors='replace'), encoding='utf-8')
                result['uart_bytes'] = len(data)
                result['uart_sha256'] = sha(out / 'uart.bin')
                result['telemetry'] = samples
                if len(samples) >= 2:
                    result['completed_video_frames_per_second'] = (
                        (samples[-1]['video_frames'] - samples[0]['video_frames']) & 0xffffffff
                    ) / (samples[-1]['unix_seconds'] - samples[0]['unix_seconds'])
                result['status'] = 'SESSION_COMPLETED_CHECK_UART'
    except Exception as exc:
        result.update(status='FAIL', error=repr(exc))
        raise
    finally:
        if server is not None:
            server.terminate()
            try:
                server.wait(timeout=5)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait(timeout=5)
        result['resources_released'] = True
        (out / 'RESULT.json').write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
        print('\nEvidence: ' + str(out), flush=True)


if __name__ == '__main__':
    main()
