"""Two-clock lifecycle prototype against the actual writer/DMA/DDR fixture."""
import argparse
import os
from pathlib import Path
import run as c
import cpu
from implementation import no_other_heavy


def main(engine, attempt, collect_only=False):
    no_other_heavy()
    c.verify()
    baseline = c.read(c.REPO/'evidence/C10_VISION_NATIVE_20261030/BRIDGE_VERILATOR_r1.json')
    sources = []
    for name, digest in baseline['source_sha256'].items():
        path = Path(name)
        if c.sha(path) != digest:
            raise RuntimeError('qualified writer input changed: '+name)
        if path.name != 'tb_write_bridge.sv':
            sources.append(path)
    sources += [c.REPO/'experiments/vision_closure'/p for p in
                ['vision_frame_rearm.sv', 'tb_rearm.sv']]
    locked = {str(p): c.sha(p) for p in sources}
    folder = c.OUT/('rearm_'+engine+'_r'+str(attempt))
    folder.mkdir(exist_ok=collect_only)
    row = {'status':'RUNNING', 'source_sha256':locked,
           'scope':'ISOLATED_LIFECYCLE_REAL_PACKET_CDC_MIRROR_WRITER_DMA4DDR_AXI_DDR_MODEL; not endpoint, CPU, two Graph74 frames, physical implementation or BOARD',
           'idle_contract':'local accepted commands and responses consumed; UI all queues/buffers/native reads/final B drained. Integration must expose actual engine idle, never infer from a fixed delay.'}
    target = c.EVIDENCE/('REARM_'+engine.upper()+'_r'+str(attempt)+'.json')
    if collect_only:
        row=c.read(target)
        if row['source_sha256']!=locked or len(row.get('steps',[]))!=3:
            raise RuntimeError('cannot collect missing/changed simulation')
        row['collector_recovery']='Python3.8 lacks str.removeprefix; simulation not repeated'
    else:
        c.write(target,row)
    environment = None
    if engine == 'modelsim':
        temp = folder/'temp'
        temp.mkdir(exist_ok=collect_only)
        environment = dict(os.environ, TEMP=str(temp), TMP=str(temp))
        tool = Path('A:/modletech64_2020.4/win64')
        script = folder/'run.do'
        script.write_text('onerror {quit -force -code 1}\nonbreak {quit -force -code 1}\nrun -all\n'
                          'if {![file exists qualification.done]} {quit -force -code 2}\nquit -force -code 0\n')
        commands = [('library',[tool/'vlib.exe','work'],30),
                    ('compile',[tool/'vlog.exe','-sv',*sources],90),
                    ('execute',[tool/'vsim.exe','-c','-t','1ps','work.tb_rearm','-do',script],60)]
    else:
        obj='/tmp/c10-closure-rearm-r1-obj'
        commands=[('compile',['wsl','-d','Ubuntu-A','--cd',cpu.wsl(folder),'--',
                              'verilator','--binary','--timing','--assert','-Wno-fatal','-j','2',
                              '--top-module','tb_rearm','--Mdir',obj,'-o','sim',*[cpu.wsl(p) for p in sources]],120),
                  ('execute',['wsl','-d','Ubuntu-A','--cd',cpu.wsl(folder),'--','timeout','30s',obj+'/sim'],40)]
    if not collect_only:
        row['steps']=[]
    for name,command,budget in ([] if collect_only else commands):
        result=c.step(folder,name,command,budget,env=environment)
        row['steps'].append(result)
        c.write(target,row)
        if result['exit_code']:
            row['status']='FAIL_'+name.upper()
            c.write(target,row)
            raise RuntimeError('first rearm failure: '+str(folder))
    log=(folder/'execute.log').read_text(errors='replace')
    if any(step['exit_code'] for step in row['steps']) or not (folder/'qualification.done').exists() or 'CLOSURE_REARM_PASS' not in log:
        row['status']='FAIL_NO_COMPLETION_MARKER'
    elif any(c.sha(p)!=digest for p,digest in locked.items()):
        row['status']='FAIL_SOURCE_MUTATED'
    else:
        row['status']='PASS_ISOLATED_REARM_REAL_WRITER_DDR_ONLY'
    row['markers']=[line[2:] if line.startswith('# ') else line for line in log.splitlines() if 'CLOSURE_REARM_' in line]
    c.write(target,row)
    if not row['status'].startswith('PASS'):
        raise RuntimeError(row['status'])
    print(row['status'],row['markers'],flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('engine',choices=['modelsim','verilator'])
    p.add_argument('--attempt',type=int,default=1)
    p.add_argument('--collect-only',action='store_true')
    args=p.parse_args()
    main(args.engine,args.attempt,args.collect_only)
