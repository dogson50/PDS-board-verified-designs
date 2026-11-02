import json
from pathlib import Path
import subprocess
import sys

package = Path('C:/Users/xj_desktop/c10_rc2_first_board_20261102')
output = Path('C:/Users/xj_desktop/v1_health_20261102_morning_r1')
assert not output.exists(), 'Refuse to overwrite prior evidence'
command = [sys.executable, '-B', '-u', str(package / 'board_handoff.py'), 'v1-health',
           '--onsite-confirmed', '--authorize-v1-sram', '--output', str(output)]
print('AUTHORIZED_V1_HEALTH_BEGIN_NO_RC2_PROGRAMMING', json.dumps(command), flush=True)
done = subprocess.run(command, cwd=package, stdin=subprocess.DEVNULL, timeout=590,
                      creationflags=subprocess.CREATE_NO_WINDOW)
print('AUTHORIZED_V1_HEALTH_EXIT', done.returncode, flush=True)
if (output / 'RESULT.json').exists():
    print((output / 'RESULT.json').read_text(encoding='utf-8'), flush=True)
raise SystemExit(done.returncode)
