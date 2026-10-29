"""Single isolated APM Z-feedback folding primitive; no production RTL rewrite."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from modelsim_result_gate import result_gate
from run_c10_boot_placement import REPO, PDS, read, sha, write
from run_c10_sd_cpu import wsl

ROOT=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/folded_mac_feedback_r1')
EVIDENCE=REPO/'evidence/C10_FOLDED_MAC_FEEDBACK_20261030'
RTL=REPO/'third_party/p125-npu/rtl/p125_npu_c10_20261028'
CELL=REPO/'tests/rtl/c10_folded_mac2.sv'
TB=REPO/'tests/tb_c10_folded_mac2.sv'
VENDOR=Path('A:/pango/PDS_2025.2-ads/arch/vendor/pango/verilog/simulation/GTP_APM_E2.v')


def execute(out,name,command,budget=120):
    log=out/(name+'.log')
    if log.exists():raise RuntimeError('refuse repeat step '+str(log))
    start=time.monotonic()
    with log.open('wb') as stream:
        try:code=subprocess.run([str(t) for t in command],cwd=out,stdout=stream,stderr=subprocess.STDOUT,timeout=budget).returncode
        except subprocess.TimeoutExpired:code=None
    row={'name':name,'exit_code':code,'seconds':round(time.monotonic()-start,3),
         'command':[str(t) for t in command],'log_sha256':sha(log)}
    write(out/(name+'.json'),row)
    if code!=0:raise RuntimeError('step failed '+str(log))
    return row


def directed():
    if (ROOT/'DIRECTED.json').exists():raise RuntimeError('do not repeat qualified primitive')
    ROOT.mkdir(exist_ok=True);EVIDENCE.mkdir(exist_ok=True)
    files=[CELL,TB,RTL/'bbl_mac2_s8_exact.sv',RTL/'bbl_mac2_s8_apm.sv',VENDOR,VENDOR.parent/'GTP_GRS.v']
    attempt=ROOT/'directed_r3';attempt.mkdir(exist_ok=False)
    write(attempt/'INPUTS.json',{'inputs_sha256':{str(p):sha(p) for p in files},'prior_failures':['Original ModelSim load required GRS_INST.GRSNET despite GRS_EN=FALSE. Added actual vendor GTP_GRS instance to TB, not DUT.','r2 observer compared canonical wrap-count storage to signed32. Baseline and candidate identical00ffff23; formal exact_retire_decode converts toffffff23. r3 keeps bitwise baseline comparison AND applies exact production decode for independent arithmetic oracle; DUT unchanged.']})
    out=attempt/'modelsim';out.mkdir()
    model=Path('A:/modletech64_2020.4/win64')
    ini=out/'modelsim.ini';ini.write_text('[Library]\nwork = '+(out/'work').as_posix()+'\n')
    rows=[execute(out,'library',[model/'vlib.exe','work']),
          execute(out,'compile',[model/'vlog.exe','-sv','-modelsimini',ini]+files),
          execute(out,'simulate',[model/'vsim.exe','-batch','-modelsimini',ini,'-onfinish','stop','work.tb_c10_folded_mac2','-do',result_gate('C10_FOLDED_MAC_PASS',out/'qualification.done')])]
    if 'C10_FOLDED_MAC_PASS comparisons=56' not in (out/'simulate.log').read_text(errors='replace'):
        raise RuntimeError('missing numeric comparisons')
    out=attempt/'verilator';out.mkdir()
    rows.append(execute(out,'compile',['wsl','-d','Ubuntu-A','--','verilator','--binary','--timing','-Wno-fatal','--top-module','tb_c10_folded_mac2','-j','4','--Mdir',wsl(out/'obj'),'-o','sim']+[wsl(p) for p in files]))
    rows.append(execute(out,'simulate',['wsl','-d','Ubuntu-A','--','bash','-lc','cd '+wsl(out)+' && ./obj/sim']))
    if 'C10_FOLDED_MAC_PASS comparisons=56' not in (out/'simulate.log').read_text(errors='replace') or (out/'qualification.done').read_text()!='C10_FOLDED_MAC_PASS':
        raise RuntimeError('Verilator numeric gate')
    result={'status':'PASS_DIRECTED_LOCAL_CELL_VENDOR_APM_MODEL_NOT_FULL_COMPUTE',
        'steps':rows,'inputs_sha256':{str(p):sha(p) for p in files},
        'scope':'Two adjacent rows sharing B columns, four exact32 accumulators, K1/2/33/2304 signed24 wrap, gaps, continuation and reset mid-packet. No graph/AXI/Fence/SoC claim.',
        'hypothesis':'Replace two simultaneous APM pairs by one APM with MODEZ=2 restoring registered per-virtual low24 sums; feed accepts every2cycles; no K replay RAM or DDR reread.',
        'budget':'Only cell simulation and two small syntheses; no Full74/SoC until a complete controller/retirement prototype is qualified.',
        'stop':'Any numeric mismatch, vendor/cross-tool discrepancy, added DRM, no APM saving, or impractical local feedback timing stops expansion.'}
    write(ROOT/'DIRECTED.json',result);write(EVIDENCE/'DIRECTED.json',result)
    for name in ['modelsim','verilator']:
        for file in ['compile.log','simulate.log']:shutil.copy2(attempt/name/file,EVIDENCE/(name+'_'+file))
    print(json.dumps({'status':result['status']}),flush=True)


def synth():
    directed=read(ROOT/'DIRECTED.json')
    for path,digest in directed['inputs_sha256'].items():
        if sha(Path(path))!=digest:raise RuntimeError('qualified source changed')
    results={}
    for top in ['c10_folded_mac2_baseline','c10_folded_mac2']:
        out=ROOT/top;out.mkdir(exist_ok=False)
        fdc=out/'clock.fdc';fdc.write_text('create_clock -name npu50 -period 20 [get_ports clk]\n')
        files=[CELL,RTL/'bbl_mac2_s8_exact.sv',RTL/'bbl_mac2_s8_apm.sv']
        script=out/'run.tcl'
        script.write_text('''create_project {%s} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
%s
add_constraint {%s}
set_option -options {top_module %s top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1}} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 3
save_project
exit
'''%((out/'cell.pds').as_posix(),'\n'.join('add_design {'+p.as_posix()+'} -library work' for p in files),fdc.as_posix(),top))
        run=execute(out,'pds',[PDS,'-file',script],budget=220)
        text=(out/'pds.log').read_text(errors='replace')
        if 'Process "Synthesize" done.' not in text or 'Memory alloc failed' in text:raise RuntimeError('incomplete module synthesis')
        resources={}
        for key,pattern in [('lut',r'Total LUTs:\s+(\d+)'),('lutram',r'LUTs as dram:\s+(\d+)'),('ff',r'Total Registers:\s+(\d+)'),('drm',r'Total DRMs =\s+([\d.]+)'),('apm',r'Total APMs =\s+([\d.]+)')]:
            values=re.findall(pattern,text)
            if values:resources[key]=float(values[-1])
        vm=out/('prj_tasks/syn_1/synthesize/'+top+'_syn.vm')
        snr=out/('prj_tasks/syn_1/synthesize/'+top+'.snr')
        reports=list((out/'prj_tasks/syn_1/synthesize').glob('*.snr'))
        results[top]={'run':run,'resources':resources,'vm_sha256':sha(vm),
            'report_paths':[str(p) for p in reports],'report_sha256':{str(p):sha(p) for p in reports}}
        shutil.copy2(out/'pds.log',EVIDENCE/(top+'.log'))
        for p in reports:shutil.copy2(p,EVIDENCE/p.name)
    old=results['c10_folded_mac2_baseline']['resources'];new=results['c10_folded_mac2']['resources']
    result={'status':'PASS_CELL_RESOURCE_SCREEN_NOT_SOC' if new.get('apm')==1 and old.get('apm')==2 and new.get('drm')==0 else 'REJECT_CELL_MAPPING',
        'runs':results,'deltas':{k:new[k]-old[k] for k in new},
        'scope':'Tiny mapped primitive only; multiplying module counts is an estimate, not full SoC results. Full Compute handshake/retirement and new Full74 remain pending.'}
    write(ROOT/'SYNTHESIS.json',result);write(EVIDENCE/'SYNTHESIS.json',result)
    print(json.dumps(result),flush=True)


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('stage',choices=['directed','synth']);args=ap.parse_args()
    {'directed':directed,'synth':synth}[args.stage]()
