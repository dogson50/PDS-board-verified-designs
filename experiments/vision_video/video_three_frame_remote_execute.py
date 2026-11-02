"""Execute exactly the user-authorized three-frame session; preserve every result."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

root = Path('C:/Users/xj_desktop/c10_video_three_frame_20261102_r1')
package = root / 'board_package'
assert hashlib.sha256((package / 'PACKAGE.json').read_bytes()).hexdigest() == \
    '510e4c99bae32553645baa76661ea46e28e850de56783005552ff59bce5083cb'
precheck = subprocess.run([sys.executable, '-B', str(package / 'video_three_frame_run.py'),
                          'precheck'], capture_output=True, timeout=30)
(root / 'precheck.stdout').write_bytes(precheck.stdout)
(root / 'precheck.stderr').write_bytes(precheck.stderr)
print(precheck.stdout.decode('utf-8', errors='replace'), end='', flush=True)
assert precheck.returncode == 0, precheck.stderr
command = [sys.executable, '-B', '-u', str(package / 'video_three_frame_run.py'), 'run',
           '--authorize-three-frames', '--output', str(root / 'board_result')]
print(json.dumps(dict(command=command, authorized_configurations=1,
                      authorized_frames=3)), flush=True)
run = subprocess.run(command, capture_output=True, timeout=405)
(root / 'runner.stdout').write_bytes(run.stdout)
(root / 'runner.stderr').write_bytes(run.stderr)
print(run.stdout.decode('utf-8', errors='replace'), flush=True)
print(run.stderr.decode('utf-8', errors='replace'), file=sys.stderr, flush=True)
files = [dict(path=str(p.relative_to(root)), bytes=p.stat().st_size,
              sha256=hashlib.sha256(p.read_bytes()).hexdigest())
         for p in sorted(root.rglob('*')) if p.is_file() and '__pycache__' not in p.parts]
(root / 'REMOTE_FILES.json').write_text(json.dumps(files, indent=2) + '\n', 'utf-8')
raise SystemExit(run.returncode)
