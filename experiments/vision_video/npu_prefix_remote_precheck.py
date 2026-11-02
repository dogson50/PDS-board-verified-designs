"""Read the staged package and run default offline checks, never a board action."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

root=Path('C:/Users/xj_desktop/c10_npu_prefix_20261102_r1')
package=root/'board_package'
manifest=package/'PACKAGE.json'
run=subprocess.run([sys.executable,'-B',str(package/'npu_prefix_board_run.py'),'precheck'],
                   capture_output=True,timeout=30)
(root/'precheck.stdout').write_bytes(run.stdout)
(root/'precheck.stderr').write_bytes(run.stderr)
print(json.dumps(dict(manifest_sha256=hashlib.sha256(manifest.read_bytes()).hexdigest(),
                     exit_code=run.returncode,stdout=run.stdout.decode('utf-8'),
                     stderr=run.stderr.decode('utf-8'),board_actions=0)))
raise SystemExit(run.returncode)
