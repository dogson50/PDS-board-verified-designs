"""Stage or inspect the isolated host-fixed package; never access hardware."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

root=Path('C:/Users/xj_desktop/c10_npu_prefix_20261102_r2')
if not root.exists():
    root.mkdir()
    print(json.dumps(dict(status='FRESH_STAGE_CREATED',path=str(root),board_actions=0)))
else:
    assert not (root/'board_result').exists(), 'Do not reuse a board session'
    package=root/'board_package'
    assert hashlib.sha256((package/'PACKAGE.json').read_bytes()).hexdigest() == \
        '67704388c6154374961e902970c2551997aa4df5e5739cfbddc91c0772c9bd21'
    run=subprocess.run([sys.executable,'-B',str(package/'npu_prefix_board_run.py'),'precheck'],
                       capture_output=True,timeout=30)
    (root/'precheck.stdout').write_bytes(run.stdout)
    (root/'precheck.stderr').write_bytes(run.stderr)
    print(json.dumps(dict(status='REMOTE_OFFLINE_PRECHECK',exit_code=run.returncode,
                         stdout=run.stdout.decode(),stderr=run.stderr.decode(),board_actions=0)))
    raise SystemExit(run.returncode)
