"""Compare fixed images across simulators and report controlled DOT4 gains."""
import json
from pathlib import Path
import re
import subprocess

root=Path(__file__).resolve().parents[2]
out=root/'.build/int8-custom'
rows=[]
def read(path):
    raw=path.read_bytes()
    return raw.decode('utf-16' if raw.startswith(b'\xff\xfe') else 'utf-8-sig')
for workload in range(4):
    for backend in range(3):
        stem='w%d-b%d'%(workload,backend)
        logs=[read(out/(stem+'-'+sim+'.log')) for sim in ['wsl','modelsim']]
        metrics=[]
        for text in logs:
            assert 'CONTROLLED_PASS' in text and 'CONTROLLED_FAIL' not in text
            match=re.search(r'DOT4_METRICS workload=(\d+) backend=(\d+) cycles=(\d+) retired=(\d+) checksum=(\d+)',text)
            assert match
            metrics.append(list(map(int,match.groups())))
        assert metrics[0]==metrics[1],(stem,metrics)
        _,_,cycles,retired,checksum=metrics[0]
        profile=re.search(r'WSL_WORKLOAD_PROFILE cycles=.*',logs[0]).group()
        fields={k:int(v) for k,v in re.findall(r'(\w+)=(\d+)',profile)}
        size=subprocess.check_output(['riscv64-unknown-elf-size','-A',str(out/(stem+'.elf'))],text=True)
        code=int(re.search(r'^\.text\s+(\d+)',size,re.M).group(1))
        rows.append(dict(workload=workload,backend=backend,cycles=cycles,retired=retired,cpi=cycles/retired,
                         loads=fields['load'],stores=fields['store'],checksum=checksum,code_bytes=code))
    group=rows[-3:]
    assert len({r['checksum'] for r in group})==1
    print('DOT4_GAIN workload=%d speedup=%.4f scalar=%d packed_scalar=%d custom=%d'%(workload,group[0]['cycles']/group[2]['cycles'],*[r['cycles'] for r in group]))
(out/'results.json').write_text(json.dumps(rows,indent=2)+'\n')
print('DOT4_DUAL_ENVIRONMENT_PASS')
