"""Own a qualified camera runner independently of the SSH launch session."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time


parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--manifest-sha',required=True)
parser.add_argument('--until-stop',action='store_true')
parser.add_argument('--duration',type=float,default=30)
parser.add_argument('--video-fps',type=float,default=20)
args=parser.parse_args()
root=Path(__file__).resolve().parent
package=root/'board_package'
assert hashlib.sha256((package/'PACKAGE.json').read_bytes()).hexdigest()==args.manifest_sha
assert not (root/'board_result').exists()
manifest=json.loads((package/'PACKAGE.json').read_text('utf-8'))
runner='npu_async_board_run.py' if manifest.get('async_video') else 'npu_two_frame_board_run.py'
command=[str(Path(sys.executable).with_name('python.exe')),'-B','-u',
    str(package/runner),'run','--output',str(root/'board_result')]
if manifest.get('async_video'):
    command+=['--video-fps',str(args.video_fps)]
    command+=['--until-stop'] if args.until_stop else ['--duration',str(args.duration)]
with (root/'runner.stdout').open('xb') as stdout,(root/'runner.stderr').open('xb') as stderr:
    proc=subprocess.Popen(command,stdin=subprocess.DEVNULL,stdout=stdout,stderr=stderr,
        creationflags=subprocess.CREATE_NO_WINDOW)
    state=dict(status='STARTING',supervisor_pid=os.getpid(),runner_pid=proc.pid,
        package_manifest_sha256=args.manifest_sha,started_unix_seconds=time.time(),
        bitstream_sha256=manifest['bitstream_sha256'],firmware_sha256=manifest['firmware_sha256'],
        command=command,until_stop=args.until_stop,
        stop_file=str(root/'board_result/STOP'))
    (root/'LIVE_SERVICE.json').write_text(json.dumps(state,indent=2)+'\n','utf-8')
    code=proc.wait()
state=json.loads((root/'LIVE_SERVICE.json').read_text('utf-8'))
state.update(status='STOPPED_RUNNER_EXIT',exit_code=code,ended_unix_seconds=time.time())
(root/'LIVE_SERVICE.json').write_text(json.dumps(state,indent=2)+'\n','utf-8')
rows=[dict(path=str(p.relative_to(root)),bytes=p.stat().st_size,
    sha256=hashlib.sha256(p.read_bytes()).hexdigest())
    for p in sorted((root/'board_result').rglob('*')) if p.is_file()]
(root/'REMOTE_FILES.json').write_text(json.dumps(rows,indent=2)+'\n','utf-8')
raise SystemExit(code)
