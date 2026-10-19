"""Compare raw-cycle CoreMark controls under one board lease, restoring GUI."""
from pathlib import Path
import argparse
import json
import re
import subprocess
import time

import serial
import board_session as board

R = board.R


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('audit', type=Path)
    ap.add_argument('--controls', default='controls_r2')
    a = ap.parse_args()
    audit = a.audit.resolve()
    out = audit / time.strftime('board_compare_%Y%m%d_%H%M%S')
    out.mkdir()
    result = dict(status='FAIL', resources_released=False, gui_restored=False,
                  flash_sd_writes=False, runs=[])
    controls = json.loads((audit / a.controls / 'CONTROLS.json').read_text())
    release = json.loads((R / 'evidence/RELEASE.json').read_text())
    bit = R / release['bitstream']
    assert release['timing_all_12_pass'] and release['directed_pass'] and release['freertos_smoke_pass']
    assert board.sha(bit) == release['bit_sha256']
    firmware = audit / 'freertos_demo.bin'
    assert board.sha(firmware) == json.loads((audit / 'PLAN.json').read_text())['gui_firmware_sha256']
    result.update(bit_sha256=board.sha(bit), restore_firmware_sha256=board.sha(firmware))
    loader = board.load_module('compare_loader', R / 'tools/uart_download.py')
    server = None

    def save():
        (out / 'RESULT.json').write_text(json.dumps(result, indent=2))

    def configure(name, body):
        marker = 'XINGSHU_COMPARE_' + name.upper() + '_DONE'
        tcl = out / (name + '.tcl')
        tcl.write_text('set rc [catch {\n' + body + '\n} err]\ncatch {cfg_disconnect}\n'
                       'if {$rc != 0} {puts stderr $err;exit 1}\nputs ' + marker + '\nexit 0\n')
        p = subprocess.run(['D:/pango/PDS_2025.2-ads/bin/cdt_cfg_shell.exe', '-file', str(tcl),
                            '-work_dir', str(out)], capture_output=True, timeout=120)
        text = (p.stdout + p.stderr).decode(errors='replace')
        (out / (name + '.log')).write_text(text)
        assert p.returncode == 0 and marker in text, text[-2000:]
        return text

    deadline = time.monotonic() + 1200
    while True:
        try:
            ownership = board.board_access_guard.exclusive()
            token = ownership.__enter__()
            break
        except (RuntimeError, AssertionError):
            if time.monotonic() > deadline:
                raise
            print('Waiting for shared board ownership...', flush=True)
            time.sleep(10)
    result['ownership'] = token
    try:
        port = serial.Serial(port=None, baudrate=921600, timeout=.05, write_timeout=5)
        port.dtr = False
        port.rts = False
        port.port = 'COM7'
        with port:
            def capture(seconds, name, marker=None):
                data = bytearray()
                start = time.monotonic()
                begin_at = None
                marker_at = None
                with (out / name).open('wb') as f:
                    while time.monotonic() - start < seconds:
                        chunk = port.read(port.in_waiting or 1)
                        if chunk:
                            data.extend(chunk)
                            f.write(chunk)
                            f.flush()
                            if begin_at is None and b'CM_BEGIN ' in data:
                                begin_at = time.monotonic()
                            if marker and marker in data and marker_at is None:
                                marker_at = time.monotonic()
                        if marker_at is not None and time.monotonic() - marker_at > .3:
                            break
                elapsed = (marker_at - begin_at) if marker_at is not None and begin_at is not None else None
                return data.decode('ascii', errors='replace'), elapsed

            def download(image):
                blob = image.read_bytes()
                assert 0 < len(blob) <= 0xe000
                loader.transact(port, loader.frame(loader.CMD_PING), 'PING',
                                before_attempt=loader.arm_loader_entry)
                time.sleep(.02)
                loader.transact(port, loader.frame(loader.CMD_HALT), 'HALT')
                for offset in range(0, len(blob), 1024):
                    loader.transact(port, loader.frame(loader.CMD_WRITE, 0x2000 + offset,
                                    blob[offset:offset + 1024]), 'WRITE', timeout=3)
                loader.transact(port, loader.frame(loader.CMD_RUN), 'RUN')

            try:
                if not board.listening():
                    with (out / 'server.stdout').open('wb') as so, (out / 'server.stderr').open('wb') as se:
                        server = subprocess.Popen(['D:/pango/PDS_2025.2-ads/bin/cdt_js.exe', '-port', '65420',
                                                   '-work_dir', str(out)], stdout=so, stderr=se,
                                                  creationflags=subprocess.CREATE_NO_WINDOW)
                    for _ in range(100):
                        if board.listening():
                            break
                        time.sleep(.1)
                    assert board.listening()
                scan = configure('scan', 'cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain')
                assert 'PG2L200H' in scan
                configure('program', 'cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\n'
                          'cfg_assign_file -file {' + bit.as_posix() + '} -device_index 0\n'
                          'cfg_reset_fpga -device_index 0\ncfg_program -device_index 0')
                result['same_bit_programmed'] = True
                capture(2, 'boot.uart')
                for entry in controls:
                    image = R / entry['binary']
                    assert board.sha(image) == entry['binary_sha256']
                    print('RUN ' + entry['id'], flush=True)
                    download(image)
                    raw, wall = capture(95, entry['id'] + '.uart', b'CM_DONE')
                    print(raw, flush=True)
                    counters = re.search(r'CM_COUNTERS cycles=([0-9a-fA-F]{16})', raw)
                    iterations_match = re.search(r'CM_BEGIN iterations=([0-9a-fA-F]{8})', raw)
                    assert counters and iterations_match and 'CM_DONE' in raw, 'Incomplete control output'
                    assert 'Correct operation validated.' in raw and 'ERROR!' not in raw and 'TRAP' not in raw
                    expected = dict(seedcrc=0x18f2, crclist=0xe3c1, crcmatrix=0x0747, crcstate=0x8d84) if entry['mode'] == 'validation' else dict(seedcrc=0xe9f5, crclist=0xe714, crcmatrix=0x1fd7, crcstate=0x8e3a)
                    observed = {}
                    for key, value in expected.items():
                        match = re.search(re.escape(key) + r'\s*:\s*0x([0-9a-fA-F]+)', raw)
                        assert match and int(match[1], 16) == value, 'CRC mismatch: ' + key
                        observed[key] = value
                    cycles = int(counters[1], 16)
                    iterations = int(iterations_match[1], 16)
                    seconds = cycles / 170_000_000
                    assert seconds >= 10 and wall and abs(wall - seconds) < max(.75, seconds * .05)
                    run = dict(**entry, cycles=cycles, iterations=iterations, seconds=seconds,
                               wall_seconds=wall, per_mhz=iterations * 1_000_000 / cycles,
                               per_second=iterations * 170_000_000 / cycles, crc_pass=True,
                               expected_crc=observed, uart_log=entry['id'] + '.uart')
                    result['runs'].append(run)
                    save()
                    print('RAW_CYCLE_RESULT ' + entry['id'] + ' CoreMark/MHz=' + str(run['per_mhz']), flush=True)
                result['controls_pass'] = True
            finally:
                print('RESTORING original GUI firmware', flush=True)
                download(firmware)
                raw, _ = capture(25, 'restored_gui.uart')
                print(raw, flush=True)
                markers = ['FREERTOS_BOOT', 'FREERTOS_SCHEDULER_START', 'LCD_SERVICE_READY',
                           'GUI_DDR_SB_SH_SW_PASS', 'GT911_ID=00000039 00000031 00000031 00000000']
                ticks = [int(x, 16) for x in re.findall(r'FREERTOS_STATUS tick=([0-9a-fA-F]{8})', raw)]
                faults = [int(x, 16) for x in re.findall(r'irq_faults=([0-9a-fA-F]{8})', raw)]
                assert all(m in raw for m in markers) and len(ticks) >= 3 and all(x < y for x, y in zip(ticks, ticks[1:]))
                assert faults and not max(faults) and 'FREERTOS_EXCEPTION' not in raw
                result['gui_restored'] = True
                result['restore_ticks'] = ticks
        result['status'] = 'PASS'
    except Exception as e:
        result['error'] = repr(e)
        raise
    finally:
        if server is not None:
            server.terminate()
            try:
                server.wait(timeout=10)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait(timeout=5)
        ownership.__exit__(None, None, None)
        result['resources_released'] = True
        save()
        print('Board/UART released; evidence: ' + str(out), flush=True)


if __name__ == '__main__':
    main()
