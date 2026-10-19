from pathlib import Path
import hashlib, json, runpy, shutil, sys, time, traceback, argparse

parser=argparse.ArgumentParser(description='Run only after obtaining shared-board usage rights; holds the existing shared lock.')
parser.add_argument('--source',type=Path,default=Path('E:/PDS_CPU/evidence/D750_D715_HOLD_MARGIN_100_50'))
parser.add_argument('--output',type=Path,required=True,help='New experiment parent directory; must not already contain the candidate directory')
args=parser.parse_args()
SOURCE=args.source
ROOT=args.output/SOURCE.name
EXPECTED_BIT='89a49046ca96af5225f8c041b645aae85308128dd3ceadb09e49f1a0766885ed'
ROOT.mkdir(parents=True,exist_ok=False)
BOARD=ROOT/'board';BOARD.mkdir()
for name in ['RESULT.json','SOURCE_HASHES.json','D750_D715_HOLD_MARGIN_100_50.sbit']:
    shutil.copy2(SOURCE/name,ROOT/name)
assert hashlib.sha256((ROOT/(ROOT.name+'.sbit')).read_bytes()).hexdigest()==EXPECTED_BIT
for src in (SOURCE/'board').glob('*.py'):shutil.copy2(src,BOARD/src.name)
for name in ['GOLDEN.json','boot_exact.bin']:shutil.copy2(SOURCE/'board'/name,BOARD/name)
for name in ['clock_probe','ddr_performance','ddr_validation','ddr_stress_r2']:
    shutil.copytree(SOURCE/'board'/name,BOARD/name)
sys.path.insert(0,str(BOARD))
sys.path.insert(0,'E:/PDS_CPU/handoff_20261009/work/soc200_optimization/soc_expansion_20261011')
import board_access_guard
import program_capture
from board_common import open_uart,raw_load,receive

result=dict(passed=False,flash_written=False,sd_written=False,bit_sha256=EXPECTED_BIT,output=str(ROOT),steps=[],restore_initialization=False)
try:
    with board_access_guard.exclusive() as lock:
        result['lock']=lock
        try:
            print('D750_BOARD_PROGRAM_BEGIN',flush=True)
            program_capture.run('program_0')
            boot=(BOARD/'program_0/boot.uart').read_bytes()
            assert b'CM_DONE' in boot and b'TRAP' not in boot,'CPU boot marker missing'
            result['steps'].append('volatile_configuration_and_cpu_boot')
            for name in ['measure_clock.py','run_coremark.py','run_stress.py']:
                print('D750_BOARD_STEP',name,flush=True)
                runpy.run_path(str(BOARD/name),run_name='__main__')
                result['steps'].append(name)
            result['passed']=True
        finally:
            with open_uart() as port:
                raw_load(port,(BOARD/'boot_exact.bin').read_bytes())
                receive(port,b'CM_DONE\r\n',30,BOARD/'final_restored_initialization.uart')
                result['restore_initialization']=True
except Exception as exc:
    result['passed']=False;result['error']=repr(exc);traceback.print_exc()
finally:
    (ROOT/'REPRODUCTION_RESULT.json').write_text(json.dumps(result,indent=2))
    print('D750_BOARD_RESULT',json.dumps(result),flush=True)
raise SystemExit(0 if result['passed'] and result['restore_initialization'] else 1)
