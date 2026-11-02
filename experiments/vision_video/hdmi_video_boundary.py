"""Build one read-only retained-buffer boundary probe; no hardware access here."""
from datetime import datetime
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess

from hdmi_video_probe import sha, wsl, HERE, REPO

OUT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/hdmi_video_boundary_r1')


def main():
    OUT.mkdir(exist_ok=False)
    spec = importlib.util.spec_from_file_location('layout', REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/tools/build_soc_bringup.py')
    layout = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(layout)
    for name, data in [('start.S', layout.START), ('link.ld', layout.LINK)]:
        (OUT / name).write_text(data, encoding='ascii')
    for name in ['hdmi_video_boundary.c', 'hdmi_osd_diagnostic.c']:
        shutil.copy2(HERE / name, OUT / name)
    commands = [
        ['wsl', '-d', 'Ubuntu-A', '--', 'riscv64-unknown-elf-gcc', '-march=rv32im_zicsr', '-mabi=ilp32',
         '-O2', '-ffreestanding', '-fno-builtin', '-nostdlib', '-mno-relax', '-msmall-data-limit=0', '-Wl,--no-relax',
         '-T', wsl(OUT / 'link.ld'), wsl(OUT / 'start.S'), wsl(OUT / 'hdmi_video_boundary.c'), '-lgcc', '-o', wsl(OUT / 'probe.elf')],
        ['wsl', '-d', 'Ubuntu-A', '--', 'riscv64-unknown-elf-objcopy', '-O', 'binary', wsl(OUT / 'probe.elf'), wsl(OUT / 'probe.bin')]]
    for i, command in enumerate(commands):
        with (OUT / ('build%d.log' % i)).open('wb') as log:
            run = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, timeout=60)
        if run.returncode:
            raise RuntimeError('First firmware build failure; preserve logs')
    prepare_remote(commands)


def prepare_remote(commands=None):
    image = (OUT / 'probe.bin').read_bytes()
    assert 0 < len(image) < 0xd000
    source = (HERE / 'hdmi_video_probe_remote.py').read_text(encoding='utf-8')
    replacements = [
        ("FIRMWARE_HEX = ''", 'FIRMWARE_HEX = ' + repr(image.hex())),
        ("FIRMWARE_SHA = ''", 'FIRMWARE_SHA = ' + repr(sha(OUT / 'probe.bin'))),
        ('rc2_video_snapshot_20261102_r1', 'rc2_video_boundary_20261102_r1'),
        ('RC2_VIDEO_DDR_SNAPSHOT_DONE', 'RC2_VIDEO_BOUNDARY_DONE'),
        ("match=re.search(r'RC2_VIDEO_BOUNDARY_DONE total=00000048 matches=([0-9a-f]{8})\\r\\n',text)",
         "match=re.search(r'RC2_VIDEO_BOUNDARY_DONE banks=00000003 pixels=002a3000\\r\\n',text)"),
        ("text.count('BUF=')==9", "text.count('BANK=')==3"),
        ("row.update(status='COMPLETED_READ_ONLY_SNAPSHOT_NOT_VIDEO_PASS',matches=int(match.group(1),16),total=72,uart=text)",
         "row.update(status='COMPLETED_READ_ONLY_BOUNDARY_NOT_VIDEO_PASS',banks=3,pixels=2764800,uart=text)"),
        ("deadline=time.monotonic()+10", "deadline=time.monotonic()+20")]
    for old, new in replacements:
        expected = 2 if old == 'RC2_VIDEO_DDR_SNAPSHOT_DONE' else 1
        assert source.count(old) == expected, old
        source = source.replace(old, new, expected)
    assert not (OUT / 'board_remote.py').exists()
    (OUT / 'board_remote.py').write_text(source, encoding='utf-8')
    result = dict(status='BUILT_READ_ONLY_BOUNDARY_NOT_BOARD_PASS', at=datetime.now().astimezone().isoformat(),
                  firmware_bytes=len(image), firmware_sha256=sha(OUT / 'probe.bin'), commands=commands,
                  preparation_note='Initial preparation stopped after successful compile/objcopy on two marker occurrences; corrected generator only, no recompile or board action.',
                  scope='3 retained buffers,2764800 pixel reads; no network send, video write, NPU start or FPGA reset/configuration',
                  cache_contract='Sender stopped before both probes; no video writes since prior snapshot. Existing cached lines and new cold lines refer to the same static memory epoch. Not a live-video cache coherency solution.',
                  source_sha256={str(HERE / n): sha(HERE / n) for n in ['hdmi_video_boundary.c', 'hdmi_osd_diagnostic.c', 'hdmi_video_probe_remote.py', 'hdmi_video_boundary.py']})
    (OUT / 'BUILD.json').write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
