"""Execute the single user-authorized frozen diagnostic package, without retry."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

root = Path('C:/Users/xj_desktop/c10_video_diag_authorized_20261102_r1')
package = root / 'board_package'
manifest = package / 'PACKAGE.json'
assert hashlib.sha256(manifest.read_bytes()).hexdigest() == '7261d65001148bdd9f1c9c6bf7213442346ebaaa2ce87ed5c41b5008499be1fa'
precheck = subprocess.run([sys.executable, '-B', str(package / 'video_diag_board_run.py'), 'precheck'],
                         capture_output=True, text=True, timeout=30)
print(precheck.stdout, end='', flush=True)
assert precheck.returncode == 0, precheck.stderr
command = [sys.executable, '-B', '-u', str(package / 'video_diag_board_run.py'), 'run',
           '--authorize-volatile', '--output', str(root / 'board_result')]
print(json.dumps(dict(command=command, authorized_configurations=1, authorized_frames=1)), flush=True)
run = subprocess.run(command, capture_output=True, timeout=360)
(root / 'runner.stdout').write_bytes(run.stdout)
(root / 'runner.stderr').write_bytes(run.stderr)
print(run.stdout.decode('utf-8', errors='replace'), flush=True)
print(run.stderr.decode('utf-8', errors='replace'), file=sys.stderr, flush=True)
files = [dict(path=str(p.relative_to(root)), bytes=p.stat().st_size,
              sha256=hashlib.sha256(p.read_bytes()).hexdigest())
         for p in sorted(root.rglob('*')) if p.is_file() and '__pycache__' not in p.parts]
(root / 'REMOTE_FILES.json').write_text(json.dumps(files, indent=2) + '\n', encoding='utf-8')
raise SystemExit(run.returncode)
