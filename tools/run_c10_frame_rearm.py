"""Isolated two-clock rearm protocol test, not production multiframe inference."""
import json
from pathlib import Path
import shutil
import subprocess
import time

from modelsim_result_gate import result_gate
from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl

ROOT=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/deployment_r1/frame_rearm_r1')
EVIDENCE=REPO/'evidence/C10_FRAME_REARM_20261030'
sources=[REPO/'tests/rtl/c10_frame_rearm.sv',REPO/'tests/tb_c10_frame_rearm.sv']
ROOT.mkdir(exist_ok=False)
EVIDENCE.mkdir(exist_ok=False)
rows=[]


def step(out,name,cmd,marker=None):
    log=out/(name+'.log');start=time.monotonic()
    with log.open('wb') as stream:
        try:code=subprocess.run([str(t) for t in cmd],cwd=out,stdout=stream,stderr=subprocess.STDOUT,timeout=120).returncode
        except subprocess.TimeoutExpired:code=None
    text=log.read_text(errors='replace')
    good=code==0 and (not marker or marker in text and (out/'qualification.done').read_text().strip()=='C10_REARM_PASS')
    rows.append({'name':out.name+'/'+name,'status':'PASS' if good else 'FAIL','exit_code':code,'seconds':round(time.monotonic()-start,3),'command':[str(t) for t in cmd],'log_sha256':sha(log)})
    write(ROOT/'RESULT.json',{'status':'RUNNING_OR_FAIL','steps':rows})
    shutil.copy2(log,EVIDENCE/(out.name+'_'+log.name))
    if not good:raise RuntimeError('rearm test failed: '+str(log))


model=Path('A:/modletech64_2020.4/win64')
out=ROOT/'modelsim';out.mkdir()
ini=out/'modelsim.ini';ini.write_text('[Library]\nwork = '+(out/'work').as_posix()+'\n')
step(out,'library',[model/'vlib.exe','work'])
step(out,'compile',[model/'vlog.exe','-sv','-modelsimini',ini]+sources)
step(out,'simulate',[model/'vsim.exe','-batch','-modelsimini',ini,'-onfinish','stop','work.tb_c10_frame_rearm','-do',result_gate('C10_REARM_PASS',out/'qualification.done')],'C10_REARM_PASS frames=3')
out=ROOT/'verilator';out.mkdir()
step(out,'compile',['wsl','-d','Ubuntu-A','--','verilator','--binary','--timing','-Wno-fatal','--top-module','tb_c10_frame_rearm','-j','4','--Mdir',wsl(out/'obj'),'-o','sim']+[wsl(p) for p in sources])
step(out,'simulate',['wsl','-d','Ubuntu-A','--','bash','-lc','cd '+wsl(out)+' && ./obj/sim'],'C10_REARM_PASS frames=3')
result={'status':'PASS_ISOLATED_TWO_CLOCK_COORDINATOR_NOT_ENDPOINT_INTEGRATED','scope':'3 successful handshake generations, staged DMA/MMIO/IRQ/NPU drain, timeout/no-reset safety, unconsumed result rejection; no real C10 computation, DDR preservation or multiframe inference claim',
    'steps':rows,'source_sha256':{str(p):sha(p) for p in sources},'production_rtl_changed':False}
write(ROOT/'RESULT.json',result);write(EVIDENCE/'RESULT.json',result)
print(json.dumps(result),flush=True)
