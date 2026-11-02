"""Build one isolated read-only three-frame firmware and offline package; no board APIs."""
import ast
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import zlib

import video_three_frame as v

REPO = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
FROZEN = BASE / 'rc2_video_diag_r1/timing_repair_r1/board_package'
OUT = BASE / 'board_three_frame_20261102_r1'
EVIDENCE = REPO / 'evidence/C10_RC2_VIDEO_THREE_FRAME_20261102'


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def wsl(path):
    return '/mnt/' + path.drive[0].lower() + path.as_posix()[2:]


def step(name, command, timeout=60):
    run = subprocess.run(list(map(str, command)), capture_output=True, timeout=timeout)
    (OUT / (name + '.stdout')).write_bytes(run.stdout)
    (OUT / (name + '.stderr')).write_bytes(run.stderr)
    if run.returncode:
        raise RuntimeError(name + ' failed, preserve output: ' + run.stderr.decode(errors='replace'))
    return dict(command=list(map(str, command)), exit_code=run.returncode,
                stdout_sha256=sha(OUT / (name + '.stdout')), stderr_sha256=sha(OUT / (name + '.stderr')))


def main():
    global OUT, EVIDENCE
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--revision', choices=['r1', 'r2'], default='r1')
    args = parser.parse_args()
    if args.revision != 'r1':
        OUT = BASE / ('board_three_frame_20261102_' + args.revision)
        EVIDENCE = EVIDENCE / args.revision
    frozen = json.loads((FROZEN / 'PACKAGE.json').read_text('utf-8'))
    for item in frozen['files']:
        if sha(FROZEN / item['path']) != item['sha256']:
            raise RuntimeError('Frozen package changed: ' + item['path'])
    OUT.mkdir(exist_ok=False)
    package = OUT / 'board_package'
    package.mkdir()
    names = ['video_three_frame.c', 'video_three_frame_core.h', 'video_diag_snapshot.c',
             'video_three_frame.py', 'video_diag_decode.py', 'video_three_frame_run.py', 'video_diag_board_run.py']
    for name in names:
        shutil.copy2(HERE / name, package / name)
    for name in ['start.S', 'link.ld', 'rc2_video_diag.sbit', 'rollback_prior_rc2.sbit']:
        shutil.copy2(FROZEN / name, package / name)
    tools = ['wsl', '-d', 'Ubuntu-A', '--']
    steps = {}
    steps['firmware'] = step('firmware', [*tools, 'riscv64-unknown-elf-gcc',
        '-march=rv32im_zicsr', '-mabi=ilp32', '-O2', '-ffreestanding', '-fno-builtin', '-nostdlib',
        '-mno-relax', '-msmall-data-limit=0', '-Wl,--no-relax', '-T', wsl(package / 'link.ld'),
        wsl(package / 'start.S'), wsl(package / 'video_three_frame.c'), '-lgcc',
        '-o', wsl(package / 'video_three_frame.elf')])
    steps['binary'] = step('binary', [*tools, 'riscv64-unknown-elf-objcopy', '-O', 'binary',
        wsl(package / 'video_three_frame.elf'), wsl(package / 'video_three_frame.bin')])
    if not 0 < (package / 'video_three_frame.bin').stat().st_size < 0xd000:
        raise RuntimeError('SRAM image exceeds limit')
    steps['host_compile'] = step('host_compile', [*tools, 'gcc', '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror',
        '-I', wsl(HERE), wsl(HERE / 'video_three_frame_host.c'), '-o', wsl(OUT / 'host_check')])
    checks = []
    for phase in range(3):
        data = v.expanded_words(phase)
        cases = [('good', data, v.PIXELS, v.PIXELS)]
        for index in [0, 5760, v.PIXELS - 1]:
            bad = bytearray(data)
            bad[index * 4 + 3] = 1
            cases.append(('bad_' + str(index), bytes(bad), v.PIXELS - 1, index))
        for label, content, matches, first_bad in cases:
            path = OUT / ('input_' + str(phase) + '_' + label + '.bin')
            path.write_bytes(content)
            key = str(phase) + '_' + label
            steps[key] = step(key, [*tools, wsl(OUT / 'host_check'), wsl(path), str(phase)], 15)
            fields = (OUT / (key + '.stdout')).read_text('ascii').split()
            if (int(fields[0]) != matches or int(fields[1]) != first_bad or
                    int(fields[4], 16) != zlib.crc32(content)):
                raise RuntimeError('Independent C scan/CRC mismatch: ' + key)
            checks.append(dict(case=key, matches=matches, first_bad=first_bad, crc32=fields[4]))
    steps['python_tests'] = step('python_tests', [sys.executable, '-B', '-X', 'utf8', HERE / 'test_video_three_frame.py'])
    for path in package.glob('*.py'):
        ast.parse(path.read_text('utf-8-sig'))
    manifest = dict(status='PASS_OFFLINE_THREE_FRAME_PACKAGE_NOT_BOARD', built_at=datetime.now().astimezone().isoformat(),
        bitstream_sha256=v.BIT_SHA, adf_sha256=frozen['adf_sha256'], firmware_sha256=sha(package / 'video_three_frame.bin'),
        firmware_bytes=(package / 'video_three_frame.bin').stat().st_size,
        cpu_hz=125000000, npu_hz=50000000, inputs=v.input_contract(),
        qualified_runtime=frozen['qualified_runtime'], board_link_sha256=frozen['board_link_sha256'],
        native_sender_sha256='e906ecf11ad2c30fc20ccca411efee33f75605c9d87b0398f3ad48feb84b6ff7',
        execution='One authorized same-image volatile configuration clears saturating counters; three good frames in one unchanged native sender process, ACK-gated input with no FPGA/CPU reset between frames; one stopped-input cold read per bank',
        limits='Not sustained10FPS. No deliberate packet-loss injection on board; zero-loss counters and offline negative gates required. Not NPU inference or final face qualification.',
        programming_authorized=False, files=[dict(path=p.name, bytes=p.stat().st_size, sha256=sha(p))
            for p in sorted(package.iterdir()) if p.is_file()])
    (package / 'PACKAGE.json').write_text(json.dumps(manifest, indent=2) + '\n', 'utf-8')
    steps['precheck'] = step('precheck', [sys.executable, '-B', '-X', 'utf8', package / 'video_three_frame_run.py', 'precheck'])
    denied = subprocess.run([sys.executable, '-B', str(package / 'video_three_frame_run.py'), 'run'], capture_output=True, timeout=5)
    if denied.returncode != 1 or b'authorization' not in denied.stderr:
        raise RuntimeError('Missing authorization must fail before hardware imports')
    EVIDENCE.mkdir(exist_ok=False)
    row = dict(status=manifest['status'], package=str(package), package_manifest_sha256=sha(package / 'PACKAGE.json'),
               inputs=manifest['inputs'], firmware_bytes=manifest['firmware_bytes'], firmware_sha256=manifest['firmware_sha256'],
               steps=steps, c_scan_cases=checks, authorization_negative_exit=denied.returncode,
               hardware_access=False, board_test='NOT_AUTHORIZED_NOT_RUN', source_sha256={name: sha(HERE / name) for name in names})
    (EVIDENCE / 'PRECHECK.json').write_text(json.dumps(row, indent=2) + '\n', 'utf-8')
    print(json.dumps(dict(status=row['status'], firmware_bytes=row['firmware_bytes'], c_cases=len(checks), package=str(package))))


if __name__ == '__main__':
    main()
