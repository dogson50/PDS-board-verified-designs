"""Default: offline verification. Board actions require explicit onsite and stage flags."""
import argparse
import ast
from datetime import datetime
import functools
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import socket
import sys
import time


ROOT = Path(__file__).resolve().parent
LOCK = 'E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock'
V1_SHA = 'b4a55ebb7e06d7176e6a20d9362d78fe4471b2e851bf4ecfb7f4f5e053a4b2e9'
RC2_SHA = 'fae3063ecb407b2506f81bfc4a14d926e47ea81f7bf50267abf94125822c2b3d'


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def write(path, data):
    Path(path).write_text(json.dumps(data, indent=2) + '\n', encoding='utf-8')


def precheck(pds_bin=None):
    """No process, socket, UART, JTAG, lock or remote access is performed here."""
    manifest = read(ROOT / 'MANIFEST.json')
    require(manifest['rc2_bitstream_sha256'] == RC2_SHA and
            manifest['v1_bitstream_sha256'] == V1_SHA, 'Wrong package identity')
    for row in manifest['files']:
        path = ROOT / row['relative_path']
        require(path.is_file() and path.stat().st_size == row['bytes'] and sha(path) == row['sha256'],
                'Package file missing or changed: ' + row['relative_path'])
        if path.suffix == '.py':
            ast.parse(path.read_text(encoding='utf-8-sig'), filename=str(path))
    require((ROOT / 'rc2/smoke.bin').stat().st_size == 839, 'Wrong RC2 diagnostic size')
    require((ROOT / 'rc2/expected_uart.txt').read_bytes() ==
            b'RC2_SMOKE_BEGIN\r\nRC2_SMOKE_PASS bytes=00001000 crc=48715463\r\n',
            'Wrong RC2 expected UART/CRC')
    selected = read(ROOT / 'v1/selected_build.json')
    require((selected['sha256'], selected['cpu_hz'], selected['npu_hz']) ==
            (V1_SHA, 125000000, 50000000), 'Wrong frozen V1 selected build')
    require(importlib.util.find_spec('serial') is not None, 'pyserial dependency not installed')
    if pds_bin is not None:
        for name in ['cdt_cfg_shell.exe', 'cdt_js.exe']:
            require((pds_bin / name).is_file(), 'Missing PDS configuration executable: ' + name)
    return dict(status='PASS_OFFLINE_PACKAGE_ONLY_NO_BOARD_IO', files=len(manifest['files']),
                python_syntax='PASS_AST_ONLY', baud=921600, port='COM7', hardware_accessed=False,
                rollback_image_sha256=V1_SHA, rc2_bitstream_sha256=RC2_SHA)


def validate_stage(args):
    if args.action == 'precheck':
        return
    require(args.onsite_confirmed, 'STOP: onsite power/connection/voltage/ownership confirmation required')
    if args.action == 'v1-health':
        require(args.authorize_v1_sram, 'STOP: explicit volatile V1 health stage flag required')
    elif args.action == 'rollback-v1':
        require(args.authorize_v1_rollback, 'STOP: explicit V1 rollback authorization required; never automatic')
    else:
        require(args.authorize_rc2_sram, 'STOP: separate RC2 programming authorization required')
        require(args.v1_result is not None, 'STOP: need the successful current V1 RESULT.json')
        v1 = read(args.v1_result)
        require(v1.get('status') == 'UART_BRINGUP_PASS_NOT_COMPLETE_SOC_ACCEPTANCE'
                and v1.get('bit_sha256') == V1_SHA and v1.get('done_bit_1') is True
                and v1.get('shared_lock_released') is True, 'STOP: V1 health result not qualified')
        require(all(v1.get('tests', {}).get(name, {}).get('status') == 'PASS'
                    for name in ['sram_loader', 'ddr_stress', 'cpu_clock']),
                'STOP: incomplete V1 tests')
        age = (datetime.now().astimezone() - datetime.fromisoformat(v1['updated_at'])).total_seconds()
        require(-60 <= age <= 7200 and v1.get('scanned_pango_devices') == ['PG2L200H']
                and v1.get('board_programmed') is True, 'STOP: V1 result is stale or lacks target/DONE proof')


def load_runtime():
    # Hardware dependencies are deliberately imported only after stage authorization.
    sys.path.insert(0, str(ROOT / 'tools'))
    import board_access_guard as guard
    import uart_download as uart
    require(str(guard.LOCK.resolve()).lower() == str(Path(LOCK).resolve()).lower(),
            'STOP: wrong cooperative lock path or environment override')
    require(guard.LOCK.is_file(), 'STOP: existing shared lock file missing; do not create a different lock')
    original = uart.transact
    uart.transact = functools.partial(original, retries=1)
    spec = importlib.util.spec_from_file_location('qualified_original_bringup', ROOT / 'v1/run_soc_bringup.py')
    runner = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(runner)
    return guard, uart, runner


def idle_service():
    try:
        with socket.create_connection(('127.0.0.1', 65420), timeout=.5):
            raise RuntimeError('STOP: an existing Pango configuration service must be released by its owner')
    except OSError:
        pass


def health(args, output):
    guard, uart, runner = load_runtime()
    from serial.tools import list_ports
    ports = [p for p in list_ports.comports()
             if p.vid == 0x10c4 and p.pid == 0xea60 and p.serial_number == '0001']
    require(len(ports) == 1 and ports[0].device == 'COM7', 'STOP: unexpected CP210x/COM7 identity')
    old_argv = sys.argv[:]
    sys.argv = [str(ROOT / 'v1/run_soc_bringup.py'), str(ROOT / 'v1/loader.bin'),
        '--selected-build', str(ROOT / 'v1/selected_build.json'),
        '--bitstream', str(ROOT / 'v1/d750_b044_lcd_touch_integration.sbit'),
        '--pds-bin', str(args.pds_bin), '--tools', str(ROOT / 'tools'),
        '--output', str(output), '--timeout', '30', '--bench-rounds', '0']
    try:
        with guard.exclusive():
            idle_service()
            # The unchanged qualified runner re-enters the same guard, then scans,
            # validates PG2L200H, programs volatile SRAM, checks DONE and tests UART/DDR.
            code = runner.main()
        require(code == 0, 'STOP: V1 failed; preserve RESULT.json, no retry or automatic rollback')
    finally:
        sys.argv = old_argv
    return code


def rc2_smoke(args, output):
    guard, uart, runner = load_runtime()
    import serial
    from serial.tools import list_ports
    require(not output.exists(), 'Refuse to overwrite existing board output')
    output.mkdir(parents=True)
    result = dict(status='STARTED', candidate='rc2_hdmi_centered_r1',
        bit_sha256=RC2_SHA, shared_lock_acquired=False, shared_lock_released=False,
        done_bit_1=None, board_programmed=False, tests={}, automatic_retry=False,
        flash_written=False, sd_written=False, hdmi='PENDING_ONSITE_VIDEO_OBSERVATION')
    try:
        ports = [p for p in list_ports.comports()
                 if p.vid == 0x10c4 and p.pid == 0xea60 and p.serial_number == '0001']
        require(len(ports) == 1 and ports[0].device == 'COM7', 'STOP: unexpected CP210x/COM7 identity')
        with guard.exclusive():
            result['shared_lock_acquired'] = True
            idle_service()
            port = serial.Serial(port=None, baudrate=921600, timeout=.02, write_timeout=3,
                bytesize=serial.EIGHTBITS, parity=serial.PARITY_NONE, stopbits=serial.STOPBITS_ONE,
                xonxoff=False, rtscts=False, dsrdtr=False)
            port.dtr, port.rts, port.port = False, False, 'COM7'
            with port:
                require(sha(ROOT / 'rc2/rc2_hdmi_centered.sbit') == RC2_SHA, 'RC2 image changed')
                runner.volatile_program(ROOT / 'rc2/rc2_hdmi_centered.sbit', args.pds_bin, output, result)
                expected = (ROOT / 'rc2/expected_uart.txt').read_bytes()
                result['download'] = uart.download_image(port, (ROOT / 'rc2/smoke.bin').read_bytes(),
                                                        address=0x2000, chunk=1024, run=True)
                received = bytearray()
                deadline = time.monotonic() + 30
                with (output / 'rc2_smoke.uart').open('wb') as capture:
                    while time.monotonic() < deadline:
                        block = port.read(port.in_waiting or 1)
                        capture.write(block)
                        capture.flush()
                        received.extend(block)
                        require(b'RC2_SMOKE_FAIL' not in received and b'SOC_BRINGUP_TRAP' not in received,
                                'STOP: RC2 firmware failure/trap')
                        if expected in received:
                            break
                require(expected in received, 'STOP: RC2 UART/DDR timeout or CRC output mismatch')
                result['tests']['uart_ddr'] = dict(status='PASS', uncached_address='0x90020000',
                    bytes_per_pass=4096, passes=2, final_crc32='48715463', evidence='rc2_smoke.uart')
        result['shared_lock_released'] = True
        result['status'] = 'PASS_RC2_BOARD_UART_4KIB_DDR_SMOKE_ONLY_NOT_GRAPH74_OR_HDMI'
    except Exception as exc:
        result.update(status='FAIL_STOP_NO_RETRY_NO_AUTOMATIC_ROLLBACK', error=str(exc))
    finally:
        if result['shared_lock_acquired']:
            result['shared_lock_released'] = True
        write(output / 'RESULT.json', result)
    print(json.dumps(result, indent=2))
    return 0 if result['status'].startswith('PASS_') else 1


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['precheck', 'v1-health', 'rc2-smoke', 'rollback-v1'],
                        nargs='?', default='precheck')
    parser.add_argument('--pds-bin', type=Path, default=Path('D:/pango/PDS_2025.2-ads/bin'))
    parser.add_argument('--onsite-confirmed', action='store_true')
    parser.add_argument('--authorize-v1-sram', action='store_true')
    parser.add_argument('--authorize-rc2-sram', action='store_true')
    parser.add_argument('--authorize-v1-rollback', action='store_true')
    parser.add_argument('--v1-result', type=Path)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args(argv)
    validate_stage(args)
    checked = precheck(args.pds_bin)
    if args.action == 'precheck':
        print(json.dumps(checked, indent=2))
        return 0
    require(args.output is not None, 'STOP: explicit fresh output directory required')
    require(not args.output.exists(), 'STOP: output exists; retain old evidence, no automatic retry')
    if args.action in ['v1-health', 'rollback-v1']:
        return health(args, args.output)
    return rc2_smoke(args, args.output)


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except Exception as exc:
        print('STOP:', exc, file=sys.stderr)
        raise SystemExit(1)
