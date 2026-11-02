"""Reuse all qualified firmware/Golden bytes; change host preflight ordering only."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
SOURCE = BASE/'npu_prefix_board_20261102_r2/board_package'
OUT = BASE/'npu_prefix_board_20261102_r3'
EVIDENCE = HERE.parents[1]/'evidence/C10_RC2_NPU_PREFIX_BOARD_20261102/r3'


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def main():
    assert not OUT.exists() and not EVIDENCE.exists(), 'Fresh host-only revision required'
    assert sha(SOURCE/'PACKAGE.json') == '4857f1f39ed5cea459a883dc0e20fdca7bbf2281a15fcd0fecb2713193870eaf'
    manifest = json.loads((SOURCE/'PACKAGE.json').read_text('utf-8-sig'))
    for item in manifest['files']:
        assert sha(SOURCE/item['path']) == item['sha256']
    package = OUT/'board_package'
    shutil.copytree(SOURCE,package,ignore=shutil.ignore_patterns('__pycache__'))
    shutil.copy2(HERE/'npu_prefix_board_run.py',package/'npu_prefix_board_run.py')
    manifest.update(host_revision=3,
        predecessor_package_manifest_sha256=sha(SOURCE/'PACKAGE.json'),
        host_fix='Validate unchanged qualified NIC guard before hardware imports,lock,COM7,JTAG; firmware/RTL/input/Golden unchanged')
    manifest['files'] = [dict(path=p.name,bytes=p.stat().st_size,sha256=sha(p))
        for p in sorted(package.iterdir()) if p.is_file() and p.name != 'PACKAGE.json']
    (package/'PACKAGE.json').write_text(json.dumps(manifest,indent=2)+'\n','utf-8')
    checks = []
    for label,command,expected in [
        ('host_regression',[sys.executable,'-B',str(HERE/'test_npu_prefix_host.py')],0),
        ('package_precheck',[sys.executable,'-B',str(package/'npu_prefix_board_run.py'),'precheck'],0),
        ('denied',[sys.executable,'-B',str(package/'npu_prefix_board_run.py'),'run'],1)]:
        run = subprocess.run(command,capture_output=True,timeout=30)
        for suffix,data in [('stdout',run.stdout),('stderr',run.stderr)]:
            (OUT/(label+'.'+suffix)).write_bytes(data)
        assert run.returncode == expected, (label,run.stderr)
        checks.append(dict(name=label,exit_code=run.returncode))
    for item in manifest['files']:
        if item['path'] != 'npu_prefix_board_run.py':
            assert sha(package/item['path']) == sha(SOURCE/item['path'])
    result = dict(status='PASS_HOST_FIX_OFFLINE_NOT_NEW_BOARD_RESULT',
        package_manifest_sha256=sha(package/'PACKAGE.json'), checks=checks,
        firmware_bytes=manifest['firmware_bytes'], firmware_sha256=manifest['firmware_sha256'],
        bitstream_sha256=manifest['bitstream_sha256'],
        unchanged='RTL,bitstream,9808B firmware,weights,input and both whole-output Golden',
        board_actions=0, retry_authorized=False)
    (OUT/'PREPARED.json').write_text(json.dumps(result,indent=2)+'\n','utf-8')
    EVIDENCE.mkdir(parents=True)
    for p in OUT.iterdir():
        if p.is_file():
            shutil.copy2(p,EVIDENCE/p.name)
    print(json.dumps(result,indent=2))


if __name__ == '__main__':
    main()
