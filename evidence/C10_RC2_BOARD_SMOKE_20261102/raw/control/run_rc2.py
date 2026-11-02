import json
from pathlib import Path
import subprocess
import sys

package = Path('C:/Users/xj_desktop/c10_rc2_first_board_20261102')
output = Path('C:/Users/xj_desktop/rc2_smoke_20261102_morning_r1')
assert not output.exists(), 'Refuse to overwrite prior evidence'
command = [sys.executable, '-B', '-u', str(package / 'board_handoff.py'), 'rc2-smoke',
           '--onsite-confirmed', '--authorize-rc2-sram',
           '--v1-result', 'C:/Users/xj_desktop/v1_health_20261102_morning_r1/RESULT.json',
           '--output', str(output)]
print('AUTHORIZED_RC2_SMOKE_BEGIN_NO_FLASH_SD_WRITE', json.dumps(command), flush=True)
done = subprocess.run(command, cwd=package, stdin=subprocess.DEVNULL, timeout=300,
                      creationflags=subprocess.CREATE_NO_WINDOW)
print('AUTHORIZED_RC2_SMOKE_EXIT', done.returncode, flush=True)
if (output / 'RESULT.json').exists():
    print((output / 'RESULT.json').read_text(encoding='utf-8'), flush=True)
raise SystemExit(done.returncode)
