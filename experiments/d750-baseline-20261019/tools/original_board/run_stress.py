from pathlib import Path
import json,sys,re,hashlib
from board_common import *
sys.path.insert(0,'E:/PDS_CPU/handoff_20261009/work/soc200_optimization/soc_expansion_20261011')
import board_access_guard
O=Path(__file__).parent;D=O/'stress_board_r2';D.mkdir(exist_ok=False)
build=json.loads((O/'ddr_stress_r2/BUILD.json').read_text());sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
assert sha(O/'ddr_stress_r2/stress.bin')==build['binary_sha256']
error=None;passed=False
try:
    with board_access_guard.exclusive(),open_uart() as p:
        raw_load(p,(O/'ddr_stress_r2/stress.bin').read_bytes())
        data=receive(p,b'DDR_STRESS_PASS maintenance_commands=00010000\r\n',120,D/'run.uart');print(data.decode(errors='replace'),flush=True)
        assert len(re.findall(b'DDR_STRESS_ROUND_PASS',data))==4
        assert b'FAIL' not in data and b'TRAP' not in data
        passed=True
        raw_load(p,(O/'boot_exact.bin').read_bytes());receive(p,b'CM_DONE\r\n',20,D/'restored_initial_program.uart')
except Exception as e:error=repr(e);raise
finally:
    (D/'RESULT.json').write_text(json.dumps(dict(passed=passed and error is None,error=error,base_address='0x86000000',bytes_per_round=1048576,rounds=4,maintenance_commands=65536 if passed else None,cache_bypass_method='Disjoint 256KiB sequential L1 eviction, fence.i writeback drain, then L2 clean/invalidate command 3 with completion polling before 1MiB sequential readback',binary_sha256=build['binary_sha256'],bitstream_sha256=json.loads((O.parent/'RESULT.json').read_text())['bitstream']['sha256'],flash_written=False,sd_written=False,restored_initialization_program=error is None),indent=2))
