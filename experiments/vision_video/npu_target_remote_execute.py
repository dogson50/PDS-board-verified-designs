"""Use only after a new explicit target-OSD authorization; one bounded session."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

root=Path('C:/Users/xj_desktop/c10_npu_target_osd_20261102_r1')
package=root/'board_package'
assert hashlib.sha256((package/'PACKAGE.json').read_bytes()).hexdigest()== \
    '6e9c11ccbf14060ab8588cacd17ca57f6bc2fba60e94c6e9cc8f6930ba45fd9e'
assert not (root/'board_result').exists(),'Never repeat or overwrite a board result'
command=[sys.executable,'-B','-u',str(package/'npu_full74_board_run.py'),'run',
    '--authorize-target-osd','--output',str(root/'board_result')]
print(json.dumps(dict(command=command,configurations=1,input_frames=1,npu_ops=74,
    real_weight_bytes=3169088,numeric_crc_ops=74,exact_head_output_bytes=1209600,
    expected_actual_detections=4,osd_frame_boundary_ack=True,maximum_seconds=600,
    automatic_retry=False,automatic_rollback=False,flash_write=False,sd_write=False)),flush=True)
run=subprocess.run(command,capture_output=True,timeout=600)
(root/'runner.stdout').write_bytes(run.stdout)
(root/'runner.stderr').write_bytes(run.stderr)
print(run.stdout.decode('utf-8',errors='replace'),flush=True)
print(run.stderr.decode('utf-8',errors='replace'),file=sys.stderr,flush=True)
files=[dict(path=str(p.relative_to(root)),bytes=p.stat().st_size,sha256=hashlib.sha256(p.read_bytes()).hexdigest())
       for p in sorted(root.rglob('*')) if p.is_file() and '__pycache__' not in p.parts]
(root/'REMOTE_FILES.json').write_text(json.dumps(files,indent=2)+'\n','utf-8')
raise SystemExit(run.returncode)
