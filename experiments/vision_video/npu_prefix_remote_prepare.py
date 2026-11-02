"""Fresh remote file staging only; no board, UART, JTAG or lock access."""
import json
from pathlib import Path
import socket

root=Path('C:/Users/xj_desktop/c10_npu_prefix_20261102_r1')
assert not root.exists(), 'Never overwrite a previous session'
root.mkdir()
print(json.dumps(dict(host=socket.gethostname(),staging=str(root),hardware_opened=False)))
