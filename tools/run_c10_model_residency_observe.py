"""Read-only Full74 coverage of deployment gap and resident model ownership."""
import argparse
from pathlib import Path
import shutil
import subprocess

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl
import run_c10_segment_window as window

BASE=window.EXP/'dynamic'
OUT=window.EXP/'model_residency_observer_r1'
SOURCE=REPO/'tests/c10_model_residency_observe.cpp'


def identity():
    meta=read(OUT/'PREPARED.json')
    for path,digest in meta['retained_sha256'].items():
        if sha(Path(path))!=digest:raise RuntimeError('retained model/input changed '+path)
    if sha(SOURCE)!=meta['observer_sha256']:raise RuntimeError('observer changed')
    return meta


def step(name,cmd,markers=(),budget=90,cwd=OUT):
    window.OUT=OUT
    return window.step(name,cmd,markers,budget,cwd=cwd)


def prepare():
    frozen=read(REPO/'evidence/C10_DEPLOYMENT_20261029/DYNAMIC_SUITE.json')
    original=frozen['cases']['original']
    obj=BASE/'obj'
    dependencies=[obj/'Vtb_graph74__ALL.a',*[obj/(n+'.o') for n in
        ['verilated','verilated_dpi','verilated_timing','verilated_threads']]]
    if sha(obj/'sim')!=original['sim_sha256']:raise RuntimeError('dynamic executable identity')
    manifest=read(BASE/'PREPARED.json')
    for path,digest in manifest['inputs_sha256'].items():
        if sha(Path(path))!=digest:raise RuntimeError('dynamic RTL changed '+path)
    runtime=[]
    for arg in original['command']:
        if arg.startswith('+') and '=' in arg:
            path=arg.split('=',1)[1]
            from run_c10_sd_cpu import windows
            local=windows(path)
            if local.is_file():runtime.append(local)
    OUT.mkdir(exist_ok=False)
    write(OUT/'PREPARED.json',{'status':'PREPARED_NOT_PASS',
          'retained_sha256':{str(p):sha(p) for p in [obj/'sim',*dependencies,
              obj/'Vtb_graph74_tb_graph74.h',BASE/'PREPARED.json',BASE/'tb_graph74_freertos.sv',*runtime]},
          'original_source_sha256':manifest['inputs_sha256'],'observer_sha256':sha(SOURCE),
          'dependencies':[str(p) for p in dependencies],
          'flags':original['command'][original['command'].index('./obj/sim')+1:],
          'scope':'SIM_ONLY_CPU_FREERTOS_ORIGINAL_FULL74_NEW_DDR_RESIDENCY_COVERAGE_NOT_SD_OR_MULTIFRAME_OR_BOARD',
          'clocks_mhz':{'cpu_ui':170,'npu':100},
          'hypothesis':'The22.4MB deployment gap is not read or written by real graph DMA, and47.2MB weights remain read-only. Existing numeric Golden must still pass. First deployment keeps all ZERO writes unchanged.',
          'budget':'One link60s, one original Full74900s after full-model SD run ended. No RTL recompilation, no changes to original model/inputs or production code.'})
    cmd=['wsl','-d','Ubuntu-A','--','g++','-O2','-std=c++20','-fcoroutines',
        '-I'+wsl(obj),'-I/usr/share/verilator/include','-I/usr/share/verilator/include/vltstd',
        wsl(SOURCE),*[wsl(p) for p in dependencies],'-pthread','-latomic','-o',wsl(OUT/'observe')]
    step('link',cmd,budget=60)
    identity()


def execute():
    meta=identity()
    # Refuse another heavy workload while the full-volume CPU/SD test runs.
    full=window.EXP/'full_model_cpu_r3'
    if read(full/'RUNNING.json')['status']!='ENDED_SEE_RESULT':
        raise RuntimeError('full model CPU/SD workload has not ended successfully')
    cwd=OUT/'original';cwd.mkdir(exist_ok=False)
    roms={}
    for name in ['silu.mem','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem']:
        source=BASE/name;target=cwd/name
        target.parent.mkdir(parents=True,exist_ok=True)
        shutil.copy2(source,target)
        if sha(source)!=sha(target):raise RuntimeError('observer ROM copy '+name)
        roms[str(target)]=sha(target)
    write(OUT/'RUN_PREPARED.json',{'original_prepared_sha256':sha(OUT/'PREPARED.json'),
          'rom_sha256':roms,'runner_sha256':sha(Path(__file__)),
          'reason':'Explicit runtime ROM binding in the independent working directory; original compiled RTL/library and Golden unchanged.'})
    row=step('original',['wsl','-d','Ubuntu-A','--cd',wsl(cwd),'--','timeout',
        '--signal=TERM','--kill-after=5s','900s',wsl(OUT/'observe'),*meta['flags']],
        ['PASS C10_CPU_DYNAMIC input_zero=0 ops=74 conv=63 raw=15097600 products=4371456000 detections=4 checksum=579111 numeric_golden=1 SIM_ONLY=1',
         'C10_FULL74_RESIDENCY_OBSERVER_COMPLETE_REQUIRES_ORIGINAL_GOLDEN_PASS'],budget=915,cwd=cwd)
    metrics=read(cwd/'residency_metrics.json')
    if any(metrics[k]!=0 for k in ['scratch_reads','scratch_writes','weight_writes']):
        raise RuntimeError('residency invariant')
    identity()
    if any(sha(Path(p))!=digest for p,digest in roms.items()):
        raise RuntimeError('observer runtime ROM changed')
    row.update(status='PASS_ORIGINAL_FULL74_NEW_SIM_ONLY_DDR_RESIDENCY_COVERAGE',metrics=metrics,
               scope=meta['scope'],clocks_mhz=meta['clocks_mhz'])
    write(OUT/'RESULT.json',row)
    dest=REPO/'evidence/C10_MODEL_RESIDENCY_20261030';dest.mkdir(exist_ok=False)
    (dest/'.gitattributes').write_text('* -text -whitespace\n')
    for p in OUT.iterdir():
        if p.suffix in ['.json','.log']:shutil.copy2(p,dest/p.name)
    shutil.copy2(cwd/'residency_metrics.json',dest/'residency_metrics.json')
    for p in [SOURCE,REPO/'tools/run_c10_model_residency_observe.py']:
        shutil.copy2(p,dest/p.name)
    write(dest/'ARCHIVE.json',{'status':row['status'],'scope':meta['scope'],
        'sha256':{p.name:sha(p) for p in dest.iterdir() if p.is_file()},
        'production_changes':False,'rearm_api':'PENDING','actual_two_full_frames':'PENDING',
        'qualification':'One original input; no general proof for arbitrary changed descriptors, future spill architectures, DMA or firmware.'})


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('stage',choices=['prepare','run'])
    a=p.parse_args();{'prepare':prepare,'run':execute}[a.stage]()
