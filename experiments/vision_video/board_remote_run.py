"""Run one authorized, file-backed remote Python action and retain transport evidence."""
import argparse
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import time


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('source', type=Path)
parser.add_argument('--label', required=True)
parser.add_argument('--budget', type=int, default=180)
parser.add_argument('--evidence-root', type=Path, default=Path(
    'A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/board_health_20261102'))
args = parser.parse_args()
folder = args.evidence_root / args.label
folder.mkdir(parents=True, exist_ok=False)
source = args.source.read_bytes()
ssh = shutil.which('ssh') or str(Path(os.environ['SystemRoot']) / 'Sysnative/OpenSSH/ssh.exe')
command = [ssh, '-i', str(Path.home() / '.ssh/id_ed25519_a800'), '-o', 'IdentitiesOnly=yes',
           '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=yes', '-o', 'ConnectTimeout=8',
           '-o', 'ServerAliveInterval=5', '-o', 'ServerAliveCountMax=2',
           'xj_desktop@xiaojun.tail1d9244.ts.net',
           'C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe -B -u -']
row = {'status': 'RUNNING', 'started_at': datetime.now().astimezone().isoformat(),
       'source': str(args.source.resolve()), 'source_sha256': hashlib.sha256(source).hexdigest(),
       'command': command, 'budget_seconds': args.budget}
result_file = folder / 'TRANSPORT.json'
result_file.write_text(json.dumps(row, indent=2) + '\n', encoding='utf-8')
print('REMOTE_ACTION_STARTED', folder, flush=True)
start = time.monotonic()
with (folder / 'stdout').open('wb') as stdout, (folder / 'stderr').open('wb') as stderr:
    process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=stdout, stderr=stderr)
    try:
        process.communicate(source, timeout=args.budget)
        row.update(exit_code=process.returncode, status='FINISHED' if process.returncode == 0 else 'FAIL_EXIT')
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait(timeout=5)
        row.update(exit_code=124, status='TIMEOUT_NO_RETRY_CHECK_REMOTE_TERMINAL')
row.update(seconds=round(time.monotonic() - start, 3), ended_at=datetime.now().astimezone().isoformat(),
           stdout_sha256=hashlib.sha256((folder / 'stdout').read_bytes()).hexdigest(),
           stderr_sha256=hashlib.sha256((folder / 'stderr').read_bytes()).hexdigest())
result_file.write_text(json.dumps(row, indent=2) + '\n', encoding='utf-8')
print(json.dumps(row), flush=True)
print((folder / 'stdout').read_text(encoding='utf-8', errors='replace')[-14000:], flush=True)
print((folder / 'stderr').read_text(encoding='utf-8', errors='replace')[-3000:], flush=True)
raise SystemExit(row['exit_code'])
