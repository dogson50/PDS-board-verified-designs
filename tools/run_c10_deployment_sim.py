"""Run current FreeRTOS Golden firmware on the frozen Full74 compiled RTL."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl, windows

ROOT=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/deployment_r1')
BASE=ROOT.parent/'boot_read_ports_r1/full74'
EVIDENCE=REPO/'evidence/C10_DEPLOYMENT_20261029'


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--firmware',type=Path,default=ROOT/'firmware_sim')
    ap.add_argument('--label',default='golden_sim')
    args=ap.parse_args()
    if not re.fullmatch('[a-z0-9_]+',args.label): raise ValueError('invalid label')
    out=ROOT/args.label
    out.mkdir(exist_ok=False)
    firmware=read(args.firmware/'C10_FIRMWARE_BUILD_RESULT.json')
    if not firmware['sim_only_preloaded'] or firmware['run_mode']!='GOLDEN_TEST':
        raise RuntimeError('this runner only qualifies explicit SIM_ONLY Golden')
    binary=args.firmware/'freertos_demo.app.bin'
    if sha(binary)!=firmware['app_bin']['sha256']: raise RuntimeError('firmware changed')
    app=out/'app.private.memh'
    app.write_text('@00300000\n'+''.join('%02x\n'%b for b in binary.read_bytes()))
    reference=read(BASE/'RESULT.json')
    for path,digest in reference['resolved_rtl_inputs_sha256'].items():
        if sha(windows(path))!=digest: raise RuntimeError('compiled RTL input changed: '+path)
    exe=BASE/'obj/sim'
    (out/'rtl/post').mkdir(parents=True)
    shutil.copy2(BASE/'silu.mem',out/'silu.mem')
    for name in ('cy_exp.mem','cy_sigmoid.mem'):
        shutil.copy2(BASE/'rtl/post'/name,out/'rtl/post'/name)
    command=reference['steps'][-1]['command'][:]
    command[command.index('--cd')+1]=wsl(out)
    command[command.index('./obj/sim')]=wsl(exe)
    command=[('+APP_PRIVATE_MEMH='+wsl(app)) if c.startswith('+APP_PRIVATE_MEMH=') else c for c in command]
    result={'status':'RUNNING','scope':'NEW_CPU_FREERTOS_GOLDEN_SIM_ONLY_PRELOAD_NO_SD_TRANSFER',
            'firmware':firmware,'app_private_memh_sha256':sha(app),
            'compiled_sim_sha256':sha(exe),'compiled_sources':reference['resolved_rtl_inputs_sha256'],
            'command':command,'sim_clocks_mhz':{'cpu_ui':170,'npu':100},
            'physical_target_is_separate':{'cpu':125,'npu':50}}
    write(out/'RESULT.json',result)
    started=time.monotonic()
    with (out/'run.log').open('wb') as stream:
        code=subprocess.run(command,cwd=out,stdout=stream,stderr=subprocess.STDOUT,timeout=930).returncode
    text=(out/'run.log').read_text(errors='replace')
    ops=[int(v) for v in re.findall(r'CPU74_OP_PASS op=(\d+)',text)]
    passed=code==0 and ops==list(range(74)) and 'PASS P125_CPU74' in text and not re.search(r'%Error|Assertion failed',text)
    result.update(status='PASS_NEW_FIRMWARE_SIM_ONLY_FULL74' if passed else 'FAIL',
                  seconds=round(time.monotonic()-started,3),exit_code=code,ops=ops,
                  run_log_sha256=sha(out/'run.log'),
                  final_markers=[line for line in text.splitlines() if 'PASS P125_CPU74' in line])
    write(out/'RESULT.json',result)
    write(EVIDENCE/(args.label.upper()+'_RESULT.json'),result)
    print(json.dumps({k:result[k] for k in ('status','seconds','exit_code','final_markers')},indent=2))
    return 0 if passed else 1


if __name__=='__main__': raise SystemExit(main())
