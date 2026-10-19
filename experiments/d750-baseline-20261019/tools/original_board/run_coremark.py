from pathlib import Path
import sys,json,time,re,hashlib,traceback
from board_common import *
sys.path.insert(0,'E:/PDS_CPU/handoff_20261009/work/soc200_optimization/soc_expansion_20261011')
import board_access_guard
O=Path(__file__).parent;G=json.loads((O/'GOLDEN.json').read_text())
C=json.loads((O/'clock_board/RESULT.json').read_text());assert C['passed']
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
records=[];error=None
try:
    with board_access_guard.exclusive(),open_uart() as p:
        for mode in ['performance','validation']:
            B=O/('ddr_'+mode);D=O/('run_ddr_'+mode);D.mkdir(exist_ok=False)
            build=json.loads((B/'BUILD.json').read_text());wrap=json.loads((B/'LAUNCH_BUILD.json').read_text())
            assert sha(B/'launch.bin')==wrap['binary_sha256'] and sha(B/'coremark.bin')==build['binary_sha256']
            print('COREMARK_START',mode,flush=True)
            before=raw_load(p,(B/'launch.bin').read_bytes())
            data=receive(p,b'CM_DONE\r\n',90,D/'run.uart');after=time.perf_counter_ns();text=data.decode(errors='replace');print(text,flush=True)
            assert 'Correct operation validated.' in text and 'ERROR!' not in text and 'Errors detected' not in text
            assert re.search(r'Iterations\s*:\s*10000\b',text) and '2K '+mode+' run parameters' in text
            crc={k:re.findall(k+r'\s*:\s*0x([0-9a-fA-F]+)',text) for k in ['seedcrc','crclist','crcmatrix','crcstate','crcfinal']};assert crc==G[mode]['crc'],crc
            m=re.search(r'CM_COUNTERS cycles=([0-9a-f]+) retired_bracket=([0-9a-f]+) cycle_begin=([0-9a-f]+) cycle_end=([0-9a-f]+) retired_begin=([0-9a-f]+) retired_end=([0-9a-f]+)',text);assert m
            cycles,retired,cb,ce,rb,re_=map(lambda x:int(x,16),m.groups());assert ce-cb==cycles>0 and re_-rb==retired>0
            assert cycles/C['max_hz']>=10
            printed=float(re.search(r'Total time \(secs\):\s*([\d.]+)',text)[1]);assert abs(printed-cycles/170000000)<1.1e-6
            host_seconds=(after-before)/1e9;assert cycles/C['max_hz']-.05<=host_seconds<=cycles/C['min_hz']+3
            record=dict(passed=True,mode=mode,location='private DDR at 0x84000000',iterations=10000,cycles=cycles,retired_wider_bracket=retired,IPC='not same CSR window; not reported',duration_seconds=cycles/C['mid_hz'],duration_lower_bound_seconds=cycles/C['max_hz'],cm_per_mhz=1e10/cycles,iterations_per_second=10000*C['mid_hz']/cycles,host_seconds=host_seconds,crc=crc,binary_sha256=build['binary_sha256'],wrapper_sha256=wrap['binary_sha256'],uart_sha256=sha(D/'run.uart'),bitstream_sha256=C['bitstream_sha256'],official_submission=False)
            (D/'RESULT.json').write_text(json.dumps(record,indent=2));records.append(record);print('COREMARK_PASS',mode,record['cm_per_mhz'],flush=True)
        raw_load(p,(O/'boot_exact.bin').read_bytes());receive(p,b'CM_DONE\r\n',20,O/'restored_initial_program.uart')
except Exception as e:error=repr(e);raise
finally:
    (O/'COREMARK_RESULT.json').write_text(json.dumps(dict(passed=len(records)==2 and error is None,records=records,error=error,flash_written=False,sd_written=False,restored_initialization_program=error is None),indent=2))
