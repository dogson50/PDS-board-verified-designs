"""Same-source folded Compute Full74, retaining every frozen numeric assertion."""
import argparse
import difflib
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl, windows
from run_c10_folded_compute import ROOT, OUT, CELL, VENDOR, EVIDENCE

BASE=ROOT.parent/'boot_read_ports_r1/full74'
FULL=ROOT/'full74'
TB=REPO/'evidence/c10_freertos_sim_only_20261029_r13/tb_graph74_freertos.sv'
GOLDEN=REPO/'evidence/C10_DEPLOYMENT_20261029/GOLDEN_SIM_RESULT.json'


def prepare():
    mapping=read(OUT/'SYNTHESIS.json')
    if (mapping['status']!='PASS_MODULE_MAPPING_ELIGIBLE_FULL74'
            or mapping['candidate_sha256']!=sha(OUT/'P125AdaptiveCompute.sv')
            or mapping['cell_sha256']!=sha(CELL)):
        raise RuntimeError('same-source module gate')
    if sha(TB)!='7877d238d007652c968526d7e91300b852fbdb2d06bb8bb65483f4d552b7b857':
        raise RuntimeError('frozen Golden test changed')
    baseline=read(BASE/'RESULT.json')
    for p,digest in baseline['resolved_rtl_inputs_sha256'].items():
        if sha(windows(p))!=digest:raise RuntimeError('baseline dependency changed '+p)
    FULL.mkdir(exist_ok=False)
    original=TB.read_text()
    anchor=' integer heights[0:73]'
    if original.count(anchor)!=1:raise RuntimeError('testbench anchor changed')
    text=original.replace(anchor," GTP_GRS GRS_INST(.GRS_N(1'b1));\n"+
        ' always@(posedge clk)if(rst_n&&ep.engine.shared.compute.fold_wait&&ep.engine.shared.compute.fire)\n'+
        '  $fatal(1,"folded compute accepted consecutive inputs");\n'+anchor)
    stressed=FULL.name=='full74_stress_r2'
    if stressed:
        failed=read(ROOT/'full74/RESULT.json')
        failed_text=(ROOT/'full74/run.log').read_text(errors='replace')
        if failed['status']!='FAIL_FULL74' or failed['ops']!=list(range(74)) or 'paired retirement region coverage incomplete region=1' not in failed_text:
            raise RuntimeError('only the diagnosed original coverage gap permits this stimulus')
        # Strengthen legal DDR stimulus; never alter any original assertion.
        diagnostic='''
 initial if($test$plusargs("COVERAGE_PROBE_ONLY"))begin
  wait(cpu_reports>=3);@(negedge clk);
  $display("RETIRE_PROBE region1_low=%0d high=%0d read=%0d hold=%0d check=%0d overlap=%0d write_stalls=%0d",
   bank_pair_monitor.low_writes[1],bank_pair_monitor.high_writes[1],bank_pair_monitor.reads[1],bank_pair_monitor.holds[1],bank_pair_monitor.checks[1],bank_pair_monitor.overlap[1],ddr.extra_stall_cycles);
  if(bank_pair_monitor.overlap[1]==0||ddr.extra_stall_cycles==0)$fatal(1,"targeted retirement overlap still not exercised");
  $display("FOLDED_RETIRE_COVERAGE_PROBE_PASS_NOT_FULL74");$finish;
 end
'''
        text=text.replace(anchor,diagnostic+anchor)
    target=FULL/'tb_graph74_freertos.sv';target.write_text(text)
    patch_name='full74_STRESS_R2_test.patch' if stressed else 'full74_test.patch'
    (EVIDENCE/patch_name).write_text(''.join(difflib.unified_diff(original.splitlines(True),text.splitlines(True),fromfile='frozen_golden_tb',tofile='folded_golden_tb')))
    lines=(BASE/'sources.f').read_text().splitlines()
    counts={'compute':0,'test':0}
    for i,line in enumerate(lines):
        if line.endswith('/P125AdaptiveCompute.sv'):
            lines[i]=wsl(OUT/'P125AdaptiveCompute.sv');counts['compute']+=1
        elif line.endswith('/tb_graph74_freertos.sv'):
            lines[i]=wsl(target);counts['test']+=1
        elif stressed and line.endswith('/shared_dma_fixture_app_preload.sv'):
            fixture=windows(line).read_text()
            old='wready<=wactive&&(!STALL||cycles%4!=1);'
            if fixture.count(old)!=1:raise RuntimeError('DDR backpressure anchor changed')
            new='wready<=wactive&&(!STALL||cycles%4!=1)&&(wcpu||cycles%2048>=1024);\n   if(wactive&&!wcpu&&cycles%2048<1024)extra_stall_cycles<=extra_stall_cycles+1;'
            fixture=fixture.replace(old,new).replace('integer cycles=0,','integer extra_stall_cycles=0;integer cycles=0,',1)
            local_fixture=FULL/'shared_dma_fixture_app_preload.sv';local_fixture.write_text(fixture)
            lines[i]=wsl(local_fixture)
    if counts!={'compute':1,'test':1}:raise RuntimeError('source replacement ambiguity')
    lines.extend([wsl(CELL),wsl(VENDOR),wsl(VENDOR.parent/'GTP_GRS.v')])
    (FULL/'sources.f').write_text('\n'.join(lines)+'\n')
    for name in ['silu.mem','boot.memh','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem']:
        dest=FULL/name;dest.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(BASE/name,dest)
    command=baseline['steps'][0]['command'][:]
    command[command.index('--cd')+1]=wsl(FULL)
    runtime=baseline['steps'][-1]['command'][:]
    runtime[runtime.index('--cd')+1]=wsl(FULL)
    app=ROOT.parent/'deployment_r1/golden_sim/app.private.memh'
    golden=read(GOLDEN)
    if sha(app)!=golden['app_private_memh_sha256']:raise RuntimeError('CPU firmware changed')
    runtime=[('+BOOT='+wsl(FULL/'boot.memh')) if p.startswith('+BOOT=') else
             ('+APP_PRIVATE_MEMH='+wsl(app)) if p.startswith('+APP_PRIVATE_MEMH=') else p for p in runtime]
    # Local directed 9127 ->17875 cycles; at most roughly 2x feed work.
    # Keep a finite 1200s host budget with the unchanged RTL watchdog.
    runtime[runtime.index('900s')]='1200s'
    payloads=[app]
    for token in runtime:
        if token.startswith('+') and '=' in token:
            key,value=token[1:].split('=',1)
            if key=='DATA':payloads.extend(windows(value)/n for n in ['rgb.mem','feature.mem'])
            elif key in ['BOOT','MODEL','RAW','QUANT','REFERENCE']:payloads.append(windows(value))
    payloads.extend(FULL/name for name in ['silu.mem','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem'])
    manifest={'status':'PREPARED_NOT_PASS','compile_command':command,'runtime_command':runtime,
        'rtl_inputs_sha256':{str(windows(p)):sha(windows(p)) for p in lines if p.startswith('/mnt/')},
        'runtime_inputs_sha256':{str(p):sha(p) for p in payloads},
        'module_result_sha256':sha(OUT/'SYNTHESIS.json'),'candidate_sha256':sha(OUT/'P125AdaptiveCompute.sv'),
        'cell_sha256':sha(CELL),'original_tb_sha256':sha(TB),'testbench_sha256':sha(target),
        'scope':'CPU/FreeRTOS instructions + shared DMA/DDR, SIM_ONLY model preload; CPU/UI170 NPU100 simulation, not CPU125/NPU50 STA or BOARD.',
        'assertions':'All original numerical, port/lifecycle/phase/coverage/post-record assertions unchanged; added GRS vendor model binding and feed-spacing assertion.',
        'budget':'Compile360s, run1200s; fatal/timeout/nonzero exit/missing all74 final marker are FAIL. No extension without a new diagnosed issue.',
        'physical_products':'io_products remains logical accepted-packet accounting (1024 per accepted virtual packet); real folded hardware peak is512 products/cycle, not1024.'}
    if stressed:manifest['stronger_stimulus']='NPU-only WREADY blocked1024/2048 UI cycles; CPU writes exempt. Actual AXI valid/stability/response protocol unchanged. All original assertions retained, prefix-only probe required before Full74.'
    write(FULL/'PREPARED.json',manifest)
    print('PREPARED_FOLDED_FULL74_NO_GOLDEN_ASSERTION_CHANGED',flush=True)


def verify_inputs():
    manifest=read(FULL/'PREPARED.json')
    for field in ['rtl_inputs_sha256','runtime_inputs_sha256']:
        for path,digest in manifest[field].items():
            if sha(Path(path))!=digest:raise RuntimeError('qualified input changed '+path)
    return manifest


def execute(stage):
    manifest=verify_inputs()
    if stage in ['run','probe']:
        compiled=read(FULL/'compile.json')
        if compiled['status']!='PASS_PROCESS_ONLY' or compiled['sim_sha256']!=sha(FULL/'obj/sim'):
            raise RuntimeError('compiled executable identity')
    path=FULL/(stage+'.log')
    if path.exists():raise RuntimeError('no blind repeated '+stage)
    command=manifest['compile_command' if stage=='compile' else 'runtime_command'][:]
    if stage=='probe':
        if FULL.name!='full74_stress_r2':raise RuntimeError('probe belongs to diagnosed stimulus only')
        command[command.index('1200s')]='200s';command.append('+COVERAGE_PROBE_ONLY')
    if stage=='run' and FULL.name=='full74_stress_r2' and read(FULL/'probe.json')['status']!='PASS_PREFIX_COVERAGE_NOT_FULL74':
        raise RuntimeError('no expensive full run before the missing coverage is demonstrated')
    start=time.monotonic()
    with path.open('wb') as stream:
        try:code=subprocess.run(command,cwd=FULL,stdout=stream,stderr=subprocess.STDOUT,timeout=360 if stage=='compile' else 1220).returncode
        except subprocess.TimeoutExpired:code=None
    record={'status':'PASS_PROCESS_ONLY' if code==0 else 'FAIL_TIMEOUT' if code is None else 'FAIL',
        'exit_code':code,'seconds':round(time.monotonic()-start,3),'command':command,'log_sha256':sha(path),
        'prepared_sha256':sha(FULL/'PREPARED.json')}
    if stage=='compile' and code==0:record['sim_sha256']=sha(FULL/'obj/sim')
    if stage=='probe':
        if code==0 and 'FOLDED_RETIRE_COVERAGE_PROBE_PASS_NOT_FULL74' in path.read_text(errors='replace'):
            record['status']='PASS_PREFIX_COVERAGE_NOT_FULL74'
        else:record['status']='FAIL_COVERAGE_PROBE'
    write(FULL/(stage+'.json'),record)
    if stage=='run':archive()
    print(json.dumps({k:record[k] for k in ['status','seconds','exit_code']}),flush=True)
    if code!=0 or record['status'].startswith('FAIL'):raise RuntimeError('folded Full74 '+stage+' failed')


def archive():
    manifest=verify_inputs();run=read(FULL/'run.json')
    text=(FULL/'run.log').read_text(errors='replace')
    marker=re.search(r'^PASS P125_CPU74 (.+)$',text,re.M)
    counts={k:int(v) for k,v in re.findall(r'(\w+)=(\d+)',marker[1])} if marker else {}
    ops=[int(v) for v in re.findall(r'CPU74_OP_PASS op=(\d+)',text)]
    golden=read(GOLDEN)
    old={k:int(v) for k,v in re.findall(r'(\w+)=(\d+)',golden['final_markers'][0])}
    required=['ops','conv','detections','raw32','quant','activated','useful','verified_bytes','full74_function','source_oracle_preloaded']
    passed=(run['exit_code']==0 and ops==list(range(74)) and all(counts.get(k)==old[k] for k in required)
        and not re.search(r'%Error|Assertion failed',text) and counts.get('DDR_aw')==counts.get('DDR_b'))
    record={'status':'PASS_NEW_FULL74_GOLDEN' if passed else 'FAIL_FULL74','counts':counts,'baseline_counts':old,
        'ops':ops,'run':run,'compile':read(FULL/'compile.json'),'candidate_sha256':manifest['candidate_sha256'],
        'cell_sha256':manifest['cell_sha256'],'manifest_sha256':sha(FULL/'PREPARED.json'),
        'actual_peak_products_per_cycle':512,'logical_products_accounting_preserved':True,
        'scope':manifest['scope'],'numeric_assertions_unchanged':True,
        'hardware_cycle_increase_percent':round((counts['hardware_cycles']/old['hardware_cycles']-1)*100,4) if passed else None}
    write(FULL/'RESULT.json',record)
    suffix='_STRESS_R2' if FULL.name=='full74_stress_r2' else ''
    write(EVIDENCE/('FULL74'+suffix+'_RESULT.json'),record)
    for name in ['PREPARED.json','compile.log','run.log']:shutil.copy2(FULL/name,EVIDENCE/('full74'+suffix+'_'+name))
    if passed:write(ROOT/'FULL74_GATE.json',dict(record,qualified_directory=str(FULL),result_sha256=sha(FULL/'RESULT.json')))
    print(json.dumps({k:record[k] for k in ['status','counts','hardware_cycle_increase_percent']}),flush=True)
    if not passed:raise RuntimeError('Full74 qualification failed: preserve first failure, no SoC synthesis')


def archive_probe():
    if FULL.name!='full74_stress_r2':raise RuntimeError('diagnosed probe only')
    manifest=verify_inputs();probe=read(FULL/'probe.json')
    text=(FULL/'probe.log').read_text(errors='replace')
    matches=re.findall(r'RETIRE_PROBE region1_low=(\d+) high=(\d+) read=(\d+) hold=(\d+) check=(\d+) overlap=(\d+) write_stalls=(\d+)',text)
    if len(matches)!=1 or probe['status']!='FAIL_COVERAGE_PROBE':
        raise RuntimeError('unexpected probe outcome; inspect before archiving')
    metrics=dict(zip(['low','high','read','hold','check','overlap','write_stalls'],map(int,matches[0])))
    record={'status':'PAUSED_NOT_QUALIFIED_FULL74','probe':probe,'metrics':metrics,
        'original_assertions_unchanged':True,'golden_unchanged':True,
        'numeric_prefix_ops':[int(v) for v in re.findall(r'CPU74_OP_PASS op=(\d+)',text)],
        'candidate_sha256':manifest['candidate_sha256'],'cell_sha256':manifest['cell_sha256'],
        'decision':'Finite strengthened-stimulus probe did not exercise required region1 overlap; no new Full74/SoC/Place/Route. Not an arithmetic or physical failure verdict.',
        'reproduce':'Use exact recorded probe command and source hashes; preserve failed coverage, do not weaken assertions.'}
    write(EVIDENCE/'COVERAGE_PROBE_RESULT.json',record)
    for name in ['PREPARED.json','probe.json','probe.log','compile.json','compile.log']:
        shutil.copy2(FULL/name,EVIDENCE/('full74_STRESS_R2_'+name))
    print(json.dumps(record),flush=True)


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('stage',choices=['prepare','compile','run','probe','archive','archive_probe']);ap.add_argument('--stress',action='store_true');args=ap.parse_args()
    if args.stress:FULL=ROOT/'full74_stress_r2'
    if args.stage in ['compile','run','probe']:execute(args.stage)
    else:globals()[args.stage]()
