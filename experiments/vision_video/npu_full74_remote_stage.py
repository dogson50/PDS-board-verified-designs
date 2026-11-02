"""Create or file-check the isolated full-graph directory, no board access."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

root=Path('C:/Users/xj_desktop/c10_npu_full74_20261102_r1')
if not root.exists():
    root.mkdir()
    print(json.dumps(dict(status='FRESH_STAGE_CREATED',path=str(root),board_actions=0)))
else:
    assert not (root/'board_result').exists(), 'Never reuse a board session'
    package=root/'board_package'
    assert hashlib.sha256((package/'PACKAGE.json').read_bytes()).hexdigest()== \
        'cc22395ceb582558685bb239b53d7c9ebf062d9533dd72ace02f0afd00b972b2'
    run=subprocess.run([sys.executable,'-B',str(package/'npu_full74_board_run.py'),'precheck'],capture_output=True,timeout=30)
    (root/'precheck.stdout').write_bytes(run.stdout)
    (root/'precheck.stderr').write_bytes(run.stderr)
    print(json.dumps(dict(status='REMOTE_OFFLINE_PRECHECK',exit_code=run.returncode,
                         stdout=run.stdout.decode(),stderr=run.stderr.decode(),board_actions=0)))
    raise SystemExit(run.returncode)
