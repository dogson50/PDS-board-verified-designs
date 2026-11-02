"""Bounded RC2 HDMI stimulus using the frozen native CAM0 colorbar sender.

Run on Xiaojun through board_remote_run.py. No JTAG, reset, UART or firmware
operation is included. Successful UDP submission is not display acceptance.
"""
from datetime import datetime
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path('C:/Users/xj_desktop/d750_v06_runtime_20261022')
TOOLS = ROOT / 'designs/v0.5.0-d750-lcd-touch-freertos-o3/tools'
HOST = ROOT / 'designs/v0.6.0-d750-175-camera-touch-integration/host'
NATIVE = ROOT / 'designs/v0.2.0-r0-ethernet-camera-720p/tools/native_winsock_wirepaced_v2_sender.exe'
OUT = Path('C:/Users/xj_desktop/rc2_hdmi_colorbar_20261102_r1')
BIT_SHA = 'fae3063ecb407b2506f81bfc4a14d926e47ea81f7bf50267abf94125822c2b3d'
EXE_SHA = 'e906ecf11ad2c30fc20ccca411efee33f75605c9d87b0398f3ad48feb84b6ff7'
sys.path[:0] = [str(TOOLS), str(HOST)]
import board_access_guard as guard
from board_link_v06 import require_board_link


def powershell(query):
    run = subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-Command', query],
                         capture_output=True, text=True, timeout=20,
                         creationflags=subprocess.CREATE_NO_WINDOW)
    assert run.returncode == 0, run.stderr
    return json.loads(run.stdout or '[]')


def stats():
    return powershell('Get-NetAdapter -InterfaceIndex 14 | Get-NetAdapterStatistics | '
                      'Select-Object Name,SentBytes,SentUnicastPackets,SentBroadcastPackets,'
                      'SentMulticastPackets,OutboundDiscardedPackets,OutboundPacketErrors | ConvertTo-Json')


OUT.mkdir(exist_ok=False)
row = {'status': 'STARTED', 'started_at': datetime.now().astimezone().isoformat(),
       'candidate': 'rc2_hdmi_centered_r1', 'bitstream_sha256': BIT_SHA,
       'source': 'fixed_eight_bar_host_pixels_no_host_inference',
       'expected_left_to_right': ['black', 'white', 'red', 'green', 'blue', 'yellow', 'cyan', 'magenta'],
       'geometry': [1280, 720], 'programmed': False, 'reset': False,
       'uart_opened': False, 'flash_written': False, 'sd_written': False,
       'network_modified': False, 'shared_lock_acquired': False,
       'shared_lock_released': False, 'display_acceptance': 'PENDING_PHYSICAL_OBSERVATION'}
try:
    assert hashlib.sha256(NATIVE.read_bytes()).hexdigest() == EXE_SHA, 'Native sender SHA mismatch'
    previous = json.loads(Path('C:/Users/xj_desktop/rc2_smoke_20261102_morning_r1/RESULT.json').read_text())
    assert previous['bit_sha256'] == BIT_SHA and previous['done_bit_1'], 'RC2 provenance mismatch'
    assert previous['status'].startswith('PASS_'), 'Prior RC2 board smoke did not pass'
    with guard.exclusive():
        row['shared_lock_acquired'] = True
        peers = powershell("Get-CimInstance Win32_Process | Where-Object {"
                           "$_.Name -match 'cdt_js|cdt_cfg_shell|openocd|native_winsock|putty|teraterm'} | "
                           'Select-Object ProcessId,Name,CommandLine | ConvertTo-Json')
        assert not peers, 'Active board client: ' + str(peers)
        row['link'] = require_board_link('169.254.188.46', '169.254.82.2', 'A4-0C-66-16-EE-E1')
        row['nic_before'] = stats()
        command = [str(NATIVE), '--target-ip', '169.254.82.2', '--target-port', '5000',
                   '--bind-ip', '169.254.188.46', '--width', '1280', '--height', '720',
                   '--fps', '10', '--frames', '600', '--payload-size', '1400',
                   '--send-buffer-bytes', '262144', '--packet-gap-us', '0',
                   '--packet-period-us', '20', '--wait-mode', 'high-res']
        row['command'] = command
        row['native_sha256'] = EXE_SHA
        print('RC2_COLORBAR_START: eight full-height bars; no FPGA reconfiguration', flush=True)
        start = time.monotonic()
        with (OUT / 'sender.stdout').open('wb') as out, (OUT / 'sender.stderr').open('wb') as err:
            child = subprocess.Popen(command, cwd=str(NATIVE.parent), stdout=out, stderr=err,
                                     creationflags=subprocess.CREATE_NO_WINDOW)
            row['owned_sender_pid'] = child.pid
            try:
                row['sender_exit_code'] = child.wait(timeout=75)
            except subprocess.TimeoutExpired:
                child.terminate()
                child.wait(timeout=5)
                raise RuntimeError('Sender exceeded 75s; own child stopped, no retry')
        row['sender_seconds'] = round(time.monotonic() - start, 3)
        row['nic_after'] = stats()
        text = (OUT / 'sender.stdout').read_text(encoding='utf-8', errors='replace')
        print(text, flush=True)
        match = re.search(r'DONE frames=(\d+).*datagrams=(\d+) wsae_nobufs_retries=(\d+)', text)
        assert row['sender_exit_code'] == 0 and match, 'Native sender failed or completion absent'
        row['submitted_frames'], row['submitted_datagrams'], row['nobufs_retries'] = map(int, match.groups())
        assert row['submitted_frames'] == 600 and row['submitted_datagrams'] == 600 * 1317, 'Incomplete submission'
        assert 'source=colorbar' in text, 'Unexpected source'
        for name in ['OutboundDiscardedPackets', 'OutboundPacketErrors']:
            assert row['nic_after'][name] == row['nic_before'][name], 'NIC TX error increment: ' + name
        row['status'] = 'PASS_HOST_COLORBAR_SUBMISSION_ONLY_DISPLAY_PENDING'
    row['shared_lock_released'] = True
except Exception as exc:
    row.update(status='FAIL_STOP_NO_RETRY', error=type(exc).__name__ + ': ' + str(exc))
finally:
    if row['shared_lock_acquired']:
        row['shared_lock_released'] = True
    row['ended_at'] = datetime.now().astimezone().isoformat()
    row['files'] = [{'path': p.name, 'bytes': p.stat().st_size,
                     'sha256': hashlib.sha256(p.read_bytes()).hexdigest()}
                    for p in sorted(OUT.iterdir()) if p.is_file()]
    (OUT / 'RESULT.json').write_text(json.dumps(row, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(row, indent=2), flush=True)
raise SystemExit(0 if row['status'].startswith('PASS_') else 1)
