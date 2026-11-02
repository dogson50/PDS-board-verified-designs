"""Host-fixed one-shot board session; requires a separate explicit authorization."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

root=Path('C:/Users/xj_desktop/c10_npu_prefix_20261102_r2')
package=root/'board_package'
assert hashlib.sha256((package/'PACKAGE.json').read_bytes()).hexdigest() == \
    '67704388c6154374961e902970c2551997aa4df5e5739cfbddc91c0772c9bd21'
assert not (root/'board_result').exists(), 'Never repeat or overwrite a prior board run'
command=[sys.executable,'-B','-u',str(package/'npu_prefix_board_run.py'),'run',
         '--authorize-prefix','--output',str(root/'board_result')]
print(json.dumps(dict(command=command,configurations=1,input_frames=1,npu_ops=[0,1],
                     exact_output_bytes=2457600,automatic_rollback=False)),flush=True)
run=subprocess.run(command,capture_output=True,timeout=405)
(root/'runner.stdout').write_bytes(run.stdout)
(root/'runner.stderr').write_bytes(run.stderr)
print(run.stdout.decode('utf-8',errors='replace'),flush=True)
print(run.stderr.decode('utf-8',errors='replace'),file=sys.stderr,flush=True)
files=[dict(path=str(p.relative_to(root)),bytes=p.stat().st_size,
            sha256=hashlib.sha256(p.read_bytes()).hexdigest())
       for p in sorted(root.rglob('*')) if p.is_file() and '__pycache__' not in p.parts]
(root/'REMOTE_FILES.json').write_text(json.dumps(files,indent=2)+'\n','utf-8')
raise SystemExit(run.returncode)
