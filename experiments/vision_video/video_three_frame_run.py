"""Default offline precheck. Exactly one same-image configuration and three frames after authorization."""
import argparse
import ast
from contextlib import ExitStack
from datetime import datetime
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import sys
import threading
import time

import video_three_frame as v

ROOT = Path(__file__).resolve().parent
RUNTIME = Path('C:/Users/xj_desktop/c10_rc2_first_board_20261102')
NATIVE = Path('C:/Users/xj_desktop/d750_v06_runtime_20261022/designs/v0.2.0-r0-ethernet-camera-720p/tools/native_winsock_wirepaced_v2_sender.exe')
LINK = Path('C:/Users/xj_desktop/d750_v06_runtime_20261022/designs/v0.6.0-d750-175-camera-touch-integration/host/board_link_v06.py')


def require(value, message):
    if not value:
        raise RuntimeError(message)


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def precheck():
    m = json.loads((ROOT / 'PACKAGE.json').read_text('utf-8-sig'))
    require(m['status'] == 'PASS_OFFLINE_THREE_FRAME_PACKAGE_NOT_BOARD', 'Incomplete offline gates')
    require(m['bitstream_sha256'] == v.BIT_SHA and (m['cpu_hz'], m['npu_hz']) == (125000000, 50000000), 'Wrong image/clocks')
    for item in m['files']:
        path = ROOT / item['path']
        require(path.parent == ROOT and path.is_file() and sha(path) == item['sha256'], 'Changed package: ' + item['path'])
        if path.suffix == '.py':
            ast.parse(path.read_text('utf-8-sig'))
    require(m['inputs'] == v.input_contract(), 'Stimulus/CRC contract changed')
    return m


def run(args):
    require(args.authorize_three_frames, 'Explicit same-image configuration and three-frame authorization required')
    require(args.output is not None and not args.output.exists(), 'Fresh explicit output required')
    m = precheck()
    for name, digest in m['qualified_runtime'].items():
        require(sha(RUNTIME / name) == digest, 'Qualified runtime changed: ' + name)
    require(sha(NATIVE) == m['native_sender_sha256'] and sha(LINK) == m['board_link_sha256'], 'Sender/NIC guard changed')
    hand = load('v3_qualified_handoff', RUNTIME / 'board_handoff.py')
    guard, uart, programmer = hand.load_runtime()
    import serial
    from serial.tools import list_ports
    startup = load('v3_startup', ROOT / 'video_diag_board_run.py')
    decoder = v.decoder()
    out = args.output
    out.mkdir(parents=True)
    row = dict(status='STARTED', started=datetime.now().astimezone().isoformat(),
               bitstream_sha256=v.BIT_SHA, firmware_sha256=m['firmware_sha256'],
               shared_lock_acquired=False, shared_lock_released=False, board_programmed=False,
               submitted_frames=0, automatic_retry=False, automatic_rollback=False,
               flash_written=False, sd_written=False, frames=[], ddr=[],
               scope='Three ACK-gated frames in one sender process; no reset between frames, not sustained10FPS')
    capture = bytearray()
    child = None
    sender_stdout = sender_stderr = None

    def stop_sender():
        if child is not None and child.poll() is None:
            child.terminate()
            child.wait(timeout=5)
        for stream in [sender_stdout, sender_stderr]:
            if stream is not None:
                stream.close()

    try:
        with guard.exclusive(), ExitStack() as session:
            row['shared_lock_acquired'] = True
            # Owned traffic is stopped before the cooperative board lock exits,
            # including any exception while a frame is being transmitted.
            session.callback(stop_sender)
            peers = subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-Command',
                "Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'cdt_js|cdt_cfg_shell|openocd|native_winsock|putty|teraterm'} | Select-Object ProcessId,Name,CommandLine | ConvertTo-Json"],
                capture_output=True, text=True, timeout=20, creationflags=subprocess.CREATE_NO_WINDOW)
            (out / 'peers.stdout').write_text(peers.stdout, 'utf-8')
            require(peers.returncode == 0 and not peers.stdout.strip(), 'Active board client; stop before configuration')
            hand.idle_service()
            ports = [p for p in list_ports.comports() if p.device == 'COM7' and p.vid == 0x10c4 and p.pid == 0xea60 and p.serial_number == '0001']
            require(len(ports) == 1, 'COM7 identity changed')
            port = serial.Serial(port=None, baudrate=921600, timeout=.03, write_timeout=3,
                bytesize=8, parity='N', stopbits=1, xonxoff=False, rtscts=False, dsrdtr=False)
            port.port, port.dtr, port.rts = 'COM7', False, False
            with port:
                programmer.volatile_program(ROOT / 'rc2_video_diag.sbit', args.pds_bin, out, row)
                row['download'] = uart.download_image(port, (ROOT / 'video_three_frame.bin').read_bytes(), address=0x2000, chunk=256)

                def receive(label, marker, budget=5):
                    data = bytearray()
                    deadline = time.monotonic() + budget
                    try:
                        while time.monotonic() < deadline:
                            data.extend(port.read(port.in_waiting or 1))
                            require(b'TRAP' not in data and b'DIAG_FAIL' not in data, 'Firmware trap/failure')
                            if marker in data:
                                capture.extend(data)
                                return data.decode('ascii')
                        raise RuntimeError('UART timeout: ' + label)
                    finally:
                        (out / (label + '.uart')).write_bytes(data)

                receive('initial', b'V3_READY commands_s_or_v_bank_phase\r\n', 15)
                records = decoder.parse(capture.decode('ascii'))
                require(set(records) == {0}, 'Missing initial snapshot')
                index = 0

                def snapshot(label):
                    nonlocal index
                    port.write(b's')
                    receive(label, b'VDG_END\r\n')
                    index += 1
                    all_records = decoder.parse(capture.decode('ascii'))
                    require(set(all_records) == set(range(index + 1)), 'Snapshot index/generation incomplete')
                    return all_records[index]

                before = records[0]
                deadline = time.monotonic() + 20
                while not startup.ready_state(before):
                    require(time.monotonic() < deadline, 'PHY/HDMI startup failed; no frames sent')
                    time.sleep(.2)
                    before = snapshot('startup_' + str(index + 1))
                require(all(before['words'][a] == 0 for a in [0xa0c, 0xa18, 0xa40, 0xb0c, 0xb10, 0xb14]), 'Not a fresh video baseline')
                row['baseline_snapshot'] = before['index']
                link = load('v3_link', LINK)
                row['link'] = link.require_board_link('169.254.188.46', '169.254.82.2', 'A4-0C-66-16-EE-E1')
                command = [str(NATIVE), '--target-ip', '169.254.82.2', '--target-port', '5000',
                    '--bind-ip', '169.254.188.46', '--width', '1280', '--height', '720', '--fps', '10',
                    '--frames', '3', '--payload-size', '1400', '--send-buffer-bytes', '262144',
                    '--packet-gap-us', '0', '--packet-period-us', '20', '--wait-mode', 'high-res',
                    '--stdin-rgb565', '--frame-idle-us', '1000', '--frame-timing-log', str(out / 'sender_timing.csv')]
                row['sender_command'] = command
                sender_stdout = (out / 'sender.stdout').open('wb')
                sender_stderr = (out / 'sender.stderr').open('wb')
                child = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=sender_stdout,
                    stderr=sender_stderr, creationflags=subprocess.CREATE_NO_WINDOW)
                previous = before
                for phase in range(3):
                    errors = []

                    def feed():
                        try:
                            child.stdin.write(v.frame565(phase))
                            child.stdin.flush()
                        except Exception as exc:
                            errors.append(str(exc))

                    feeder = threading.Thread(target=feed, daemon=True)
                    feeder.start()
                    feeder.join(3)
                    require(not feeder.is_alive() and not errors, 'Native input blocked/failed; stop owned sender')
                    row['submitted_frames'] += 1
                    deadline = time.monotonic() + 3
                    while True:
                        observed = snapshot('frame_' + str(phase) + '_poll_' + str(index + 1))
                        partial = decoder.compare(previous, observed)
                        require(not partial['fault_deltas'], 'Video fault: ' + str(partial['fault_deltas']))
                        require(observed['words'][0xb0c] <= phase + 1, 'Unexpected extra commit')
                        if (observed['words'][0xb0c] == phase + 1 and observed['words'][0xc1c] == phase + 1 and
                                partial['complete_counter_chain'] and not observed['words'][0xb38] & 4):
                            chain = v.committed_frame(previous, observed, phase, phase, phase + 1)
                            break
                        require(time.monotonic() < deadline, 'Missing complete frame/descriptor; no retry')
                    time.sleep(.05)
                    stable = snapshot('frame_' + str(phase) + '_stable')
                    readout = v.stable_display(observed, stable, phase + 1)
                    row['frames'].append(dict(frame_id=phase, bank=phase, local_sequence=phase + 1,
                                              chain=chain, stable_r0=readout))
                    previous = stable
                child.stdin.close()
                require(child.wait(timeout=3) == 0, 'Sender failed')
                sender_stdout.close()
                sender_stderr.close()
                sender_text = (out / 'sender.stdout').read_text(errors='replace')
                require(re.search(r'DONE frames=3\b.*datagrams=3951\b', sender_text) and
                        'source=stdin-rgb565' in sender_text, 'Sender did not complete exactly three frames')
                quiet = snapshot('stopped_input')
                require(all(quiet['words'][a] == previous['words'][a] for a in [0xa18, 0xb0c, 0xb18, 0xb1c, 0xb20]) and
                        not quiet['words'][0xb38] & 4, 'Video writes still active; no DDR scan')
                for phase in range(3):
                    port.write(b'v' + bytes([ord('0') + phase]) * 2)
                    text = receive('ddr_bank_' + str(phase), b'V3_READ_END\r\n', 120)
                    matches = re.findall(r'V3_DDR BANK=([0-9a-f]{8}) PHASE=([0-9a-f]{8}) MATCHES=([0-9a-f]{8}) FIRST_BAD=([0-9a-f]{8}) ACTUAL=([0-9a-f]{8}) EXPECTED=([0-9a-f]{8}) CRC=([0-9a-f]{8})', text)
                    require(len(matches) == 1, 'Incomplete DDR evidence')
                    values = [int(n, 16) for n in matches[0]]
                    require(values[:4] == [phase, phase, v.PIXELS, v.PIXELS] and
                            values[6] == int(m['inputs'][phase]['expanded_crc32'], 16), 'Full-bank DDR/CRC failure')
                    row['ddr'].append(dict(bank=phase, phase=phase, matches=values[2], crc32='%08x' % values[6]))
                row['status'] = 'PASS_THREE_GOOD_FRAMES_DDR_COMMIT_R0_NOT_SUSTAINED_VIDEO_OR_NPU'
        row['shared_lock_released'] = True
    except Exception as exc:
        row.update(status='FAIL_STOP_NO_RETRY', error=type(exc).__name__ + ': ' + str(exc))
    finally:
        if row['shared_lock_acquired']:
            row['shared_lock_released'] = True
        (out / 'combined.uart').write_bytes(capture)
        row['ended'] = datetime.now().astimezone().isoformat()
        row['files'] = [dict(path=p.name, bytes=p.stat().st_size, sha256=sha(p)) for p in sorted(out.iterdir()) if p.is_file()]
        (out / 'RESULT.json').write_text(json.dumps(row, indent=2) + '\n', 'utf-8')
        print(json.dumps(row, indent=2), flush=True)
    return 0 if row['status'].startswith('PASS_') else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['precheck', 'run'], default='precheck', nargs='?')
    parser.add_argument('--authorize-three-frames', action='store_true')
    parser.add_argument('--output', type=Path)
    parser.add_argument('--pds-bin', type=Path, default=Path('D:/pango/PDS_2025.2-ads/bin'))
    args = parser.parse_args()
    if args.action == 'precheck':
        m = precheck()
        print('PASS_OFFLINE_PRECHECK_NO_BOARD_ACCESS', len(m['files']))
        return 0
    return run(args)


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except Exception as exc:
        print('STOP:', exc, file=sys.stderr)
        raise SystemExit(1)
