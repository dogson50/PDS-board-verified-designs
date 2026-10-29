"""Bounded qualification of the simulator exit gate; no CPU/Full74 rerun."""
import json
from pathlib import Path
import subprocess
from modelsim_result_gate import result_gate
from run_c10_boot_placement import REPO, sha, write

out=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/sd_cpu_payload_r1/exit_gate')
out.mkdir(exist_ok=True)
history=out/'first_gate_failure'
if (out/'fatal.log').exists() and not history.exists():
 history.mkdir()
 for p in out.glob('*.log'):p.rename(history/p.name)
bin_dir=Path('A:/modletech64_2020.4/win64')
ini=out/'modelsim.ini'
ini.write_text('[Library]\nwork = '+(out/'work').as_posix()+'\n')
source=REPO/'tests/tb_modelsim_exit_gate.sv'
records=[]
commands=[('vlib',[bin_dir/'vlib.exe','work'],0),
          ('compile',[bin_dir/'vlog.exe','-sv','-modelsimini',ini,source],0)]
for name,flags,expected in [('nominal',[],0),('fatal',['+fatal'],1),('missing',['+missing'],1),('timeout',['+timeout'],1)]:
 commands.append((name,[bin_dir/'vsim.exe','-batch','-modelsimini',ini,'-onfinish','stop',
                  'work.tb_modelsim_exit_gate',*flags,'-do',result_gate('EXIT_GATE_PASS',out/'qualification.done')],expected))
for name,cmd,expected in commands:
 if (out/'qualification.done').exists():(out/'qualification.done').unlink()
 log=out/(name+'.log')
 with log.open('wb') as stream:
  code=subprocess.run([str(p) for p in cmd],cwd=out,stdout=stream,stderr=subprocess.STDOUT,timeout=20).returncode
 records.append({'name':name,'exit_code':code,'expected':expected,'passed':code==expected,
                 'command':[str(p) for p in cmd],'log_sha256':sha(log)})
 write(out/'RESULT.json',{'status':'RUNNING_OR_FAIL','steps':records})
 if code!=expected:raise RuntimeError(log.read_text(errors='replace'))
result={'status':'PASS_EXIT_GATE_NORMAL_FATAL_MISSING_TIMEOUT','steps':records,
        'source_sha256':sha(source),'gate_sha256':sha(REPO/'tools/modelsim_result_gate.py')}
write(out/'RESULT.json',result)
evidence=REPO/'evidence/C10_SD_CPU_PAYLOAD_20261029/exit_gate'
evidence.mkdir(exist_ok=True)
for p in [out/'RESULT.json',*out.glob('*.log')]:
 (evidence/p.name).write_bytes(p.read_bytes())
print(result['status'])
