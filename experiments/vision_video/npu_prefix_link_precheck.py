"""One read-only NIC inspection using the unchanged, qualified host guard."""
from datetime import datetime
import hashlib
import importlib.util
import json
from pathlib import Path
import time

path = Path('C:/Users/xj_desktop/d750_v06_runtime_20261022/designs/v0.6.0-d750-175-camera-touch-integration/host/board_link_v06.py')
spec = importlib.util.spec_from_file_location('qualified_link', path)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
start = time.monotonic()
row = dict(started=datetime.now().astimezone().isoformat(), board_actions=0,
           serial_opened=False, jtag_accessed=False,
           guard_sha256=hashlib.sha256(path.read_bytes()).hexdigest())
try:
    row['link'] = module.require_board_link('169.254.188.46', '169.254.82.2', 'A4-0C-66-16-EE-E1')
    row['status'] = 'PASS_READ_ONLY_NETWORK_PREFLIGHT'
except Exception as error:
    row.update(status='FAIL_READ_ONLY_NETWORK_PREFLIGHT', error=type(error).__name__+': '+str(error))
row['seconds'] = round(time.monotonic()-start, 3)
print(json.dumps(row, indent=2), flush=True)
raise SystemExit(0 if row['status'].startswith('PASS') else 1)
