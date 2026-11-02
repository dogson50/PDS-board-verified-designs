"""Stage/precheck an independent target-image package; no board device access."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

ROOT=Path('C:/Users/xj_desktop/c10_npu_target_osd_20261102_r1')
SHA='6e9c11ccbf14060ab8588cacd17ca57f6bc2fba60e94c6e9cc8f6930ba45fd9e'
if not ROOT.exists():
    ROOT.mkdir()
    print(json.dumps(dict(status='FRESH_TARGET_STAGE_CREATED',path=str(ROOT),board_actions=0)))
else:
    assert not (ROOT/'board_result').exists(),'Never reuse a board result directory'
    package=ROOT/'board_package'
    assert hashlib.sha256((package/'PACKAGE.json').read_bytes()).hexdigest()==SHA
    run=subprocess.run([sys.executable,'-B',str(package/'npu_full74_board_run.py'),'precheck'],capture_output=True,timeout=30)
    (ROOT/'precheck.stdout').write_bytes(run.stdout)
    (ROOT/'precheck.stderr').write_bytes(run.stderr)
    if run.returncode==0:
        sys.path.insert(0,str(package))
        import npu_prefix_board_run as base
        manifest=json.loads((package/'PACKAGE.json').read_text('utf-8-sig'))
        for name,digest in manifest['qualified_runtime'].items():
            assert base.sha(base.RUNTIME/name)==digest,'Qualified runtime changed:'+name
        assert base.sha(base.NATIVE)==manifest['native_sender_sha256']
        assert base.sha(base.LINK)==manifest['board_link_sha256']
    print(json.dumps(dict(status='REMOTE_TARGET_OFFLINE_PRECHECK',exit_code=run.returncode,
        package_manifest_sha256=SHA,stdout=run.stdout.decode(),stderr=run.stderr.decode(),board_actions=0)))
    raise SystemExit(run.returncode)
