from pathlib import Path
import sys,json,time,re,hashlib
from board_common import *
sys.path.insert(0,'E:/PDS_CPU/handoff_20261009/work/soc200_optimization/soc_expansion_20261011')
import board_access_guard
O=Path(__file__).parent;D=O/'clock_board';D.mkdir(exist_ok=False)
samples=[];bounds=[]
with board_access_guard.exclusive(),open_uart() as p:
    raw_load(p,(O/'clock_probe/clock.bin').read_bytes());receive(p,b'CLK_PROBE_READY',10,D/'ready.uart')
    for i in range(4):
        if i:time.sleep(10)
        p.reset_input_buffer();before=time.perf_counter_ns();p.write(b'S')
        data=receive(p,b'\r\n',5,D/f'sample_{i}.uart');after=time.perf_counter_ns()
        m=re.search(rb'CLK_SAMPLE sequence=([0-9a-f]{8}) cycles=([0-9a-f]{16})\r\n',data)
        assert m and int(m[1],16)==i+1,data
        s=dict(sequence=i+1,cycles=int(m[2],16),before_ns=before,after_ns=after);samples.append(s)
        if i:
            prev=samples[-2];delta=s['cycles']-prev['cycles']
            low=delta*1e9/(after-prev['before_ns']);high=delta*1e9/(before-prev['after_ns'])
            bounds.append(dict(min_hz=low,max_hz=high,delta_cycles=delta));print('CLOCK_INTERVAL',i,low,high,flush=True)
low=max(b['min_hz'] for b in bounds);high=min(b['max_hz'] for b in bounds)
assert 168e6<low<=high<172e6 and (high-low)/low<.005
assert samples[-1]['cycles']-samples[0]['cycles']>0xffffffff
result=dict(passed=True,min_hz=low,max_hz=high,mid_hz=(low+high)/2,samples=samples,bounds=bounds,counter_span_exceeds_32bit=True,independent_timebase='Windows QPC with UART/OS uncertainty bounds',bitstream_sha256=json.loads((O.parent/'RESULT.json').read_text())['bitstream']['sha256'])
(D/'RESULT.json').write_text(json.dumps(result,indent=2));print('D750_CLOCK_PASS',low,high,flush=True)
