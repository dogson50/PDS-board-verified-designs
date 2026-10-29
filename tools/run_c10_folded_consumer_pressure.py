"""One bounded, causal DDR backpressure stimulus after actual-consumer proof."""
import argparse
import difflib
import json
import re
from pathlib import Path
import shutil
import subprocess
import time

import run_c10_folded_full74 as full
from run_c10_boot_placement import REPO,read,write,sha
from run_c10_sd_cpu import wsl,windows

ROOT=full.ROOT
OUT=ROOT/'full74_consumer_pressure_r3'
EVIDENCE=REPO/'evidence/C10_FOLDED_CONSUMER_PRESSURE_20261030'

STIMULUS='''
 reg coverage_hold_writes=0,coverage_hold_done=0;
 integer coverage_hold_ticks=0;
 always@(posedge ui_clk)begin
  if(!rst_n)begin coverage_hold_writes<=0;coverage_hold_done<=0;coverage_hold_ticks<=0;end
  else if(!coverage_hold_done)begin
   if(!coverage_hold_writes&&ep.run_n&&ep.engine.prefix01.pixels1.fill_tile>=8)begin
    coverage_hold_writes<=1;
    $display("CONSUMER_HOLD_BEGIN tile=%0d",ep.engine.prefix01.pixels1.fill_tile);
   end else if(coverage_hold_writes)begin
    coverage_hold_ticks<=coverage_hold_ticks+1;
    if(ep.engine.prefix01.output1.ready_bank==2'b11&&
       ep.engine.prefix01.pixels1.m_valid&&!ep.engine.prefix01.pixels1.m_ready&&
       ep.engine.prefix01.pixels1.s_valid&&!ep.engine.prefix01.pixels1.s_ready)begin
     coverage_hold_writes<=0;coverage_hold_done<=1;
     $display("CONSUMER_HOLD_RELEASE ticks=%0d fill=%0d read=%0d",coverage_hold_ticks,
      ep.engine.prefix01.pixels1.fill_tile,ep.engine.prefix01.pixels1.read_tile);
    end else if(coverage_hold_ticks>=50000)begin
     $fatal(1,"CONSUMER_HOLD_BUDGET ticks=%0d fill=%0d read=%0d sv=%b sr=%b mv=%b mr=%b mirror_ready=%b mirror_fill=%0d mirror_read=%0d nw=%b nr=%b",
      coverage_hold_ticks,ep.engine.prefix01.pixels1.fill_tile,ep.engine.prefix01.pixels1.read_tile,
      ep.engine.prefix01.pixels1.s_valid,ep.engine.prefix01.pixels1.s_ready,
      ep.engine.prefix01.pixels1.m_valid,ep.engine.prefix01.pixels1.m_ready,
      ep.engine.prefix01.output1.ready_bank,ep.engine.prefix01.output1.fill_stripe,
      ep.engine.prefix01.output1.read_stripe,nw_req,nr_req);
    end
   end
  end
 end
 initial begin
  wait(cpu_reports>=3);@(negedge clk);
  $display("CONSUMER_PRESSURE_PROBE overlap=%0d held=%0d write_stalls=%0d",
   bank_pair_monitor.overlap[1],coverage_hold_ticks,ddr.extra_stall_cycles);
  if(!coverage_hold_done||coverage_hold_writes||bank_pair_monitor.overlap[1]==0||ddr.extra_stall_cycles==0)
   $fatal(1,"consumer pressure did not exercise required actual retirement overlap");
  if($test$plusargs("COVERAGE_PROBE_ONLY"))begin
   $display("CONSUMER_PRESSURE_PREFIX_PASS_NOT_FULL74");$finish;
  end
 end
'''


def prepare():
    gate=read(REPO/'evidence/C10_RETIREMENT_MIRROR_20261030/VISIBILITY_CONTROL.json')
    if gate['status']!='PASS_SAME_SOURCE_MODELSIM_VERILATOR_VISIBLE_ACTUAL_CHAIN_NOT_FULL74':
        raise RuntimeError('actual consumer cross-tool proof missing')
    original=read(ROOT/'full74/PREPARED.json')
    for field in ['rtl_inputs_sha256','runtime_inputs_sha256']:
        for p,digest in original[field].items():
            if sha(Path(p))!=digest:raise RuntimeError('original failed experiment input changed')
    OUT.mkdir(exist_ok=False);EVIDENCE.mkdir(exist_ok=False)
    text=(ROOT/'full74/tb_graph74_freertos.sv').read_text()
    anchor=' integer heights[0:73]'
    if text.count(anchor)!=1:raise RuntimeError('Golden TB anchor changed')
    text=text.replace(anchor,STIMULUS+anchor)
    anchor='  .clk(ui_clk),.rst_n,.inject_read_error'
    if text.count(anchor)!=1:raise RuntimeError('DDR instance ambiguous')
    text=text.replace(anchor,'  .diagnostic_hold_writes(coverage_hold_writes),\n'+anchor)
    tb=OUT/'tb_graph74_freertos.sv';tb.write_text(text)
    fixture=next(Path(p) for p in original['rtl_inputs_sha256'] if Path(p).name=='shared_dma_fixture_app_preload.sv')
    model=fixture.read_text();old='wready<=wactive&&(!STALL||cycles%4!=1);'
    if model.count(old)!=1:raise RuntimeError('unmodified DDR model required')
    model=model.replace(' input wire cpu_error,',' input wire diagnostic_hold_writes,\n input wire cpu_error,',1)
    model=model.replace('integer cycles=0,','integer extra_stall_cycles=0;integer cycles=0,',1)
    model=model.replace(old,'wready<=wactive&&(!STALL||cycles%4!=1)&&(wcpu||!diagnostic_hold_writes);\n'+
        '   if(wactive&&!wcpu&&diagnostic_hold_writes)extra_stall_cycles<=extra_stall_cycles+1;')
    local=OUT/fixture.name;local.write_text(model)
    lines=(ROOT/'full74/sources.f').read_text().splitlines()
    for i,line in enumerate(lines):
        if line.endswith('/tb_graph74_freertos.sv'):lines[i]=wsl(tb)
        elif line.endswith('/'+fixture.name):lines[i]=wsl(local)
    (OUT/'sources.f').write_text('\n'.join(lines)+'\n')
    for name in ['silu.mem','boot.memh','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem']:
        target=OUT/name;target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(ROOT/'full74'/name,target)
    manifest=dict(original)
    for name in ['compile_command','runtime_command']:
        manifest[name]=[wsl(OUT) if p==wsl(ROOT/'full74') else
            p.replace(wsl(ROOT/'full74/boot.memh'),wsl(OUT/'boot.memh')) for p in original[name]]
    manifest['rtl_inputs_sha256']={str(windows(p)):sha(windows(p)) for p in lines if p.startswith('/mnt/')}
    runtime={}
    for p,digest in original['runtime_inputs_sha256'].items():
        try:target=str(OUT/Path(p).relative_to(ROOT/'full74'))
        except ValueError:target=p
        runtime[target]=digest
    manifest['runtime_inputs_sha256']=runtime
    manifest.update(testbench_sha256=sha(tb),pressure_proof_sha256=sha(REPO/'evidence/C10_RETIREMENT_MIRROR_20261030/VISIBILITY_CONTROL.json'),
        original_failed_full74_manifest_sha256=sha(ROOT/'full74/PREPARED.json'),
        assertions='Every original assertion retained. Extra causal consumer pressure/coverage gate. Only DDR model WREADY is held once; no DUT force or handshake override; CPU writes and read channel unchanged.',
        budget='Compile360s, mandatory prefix probe200s, hold<=50000UI clocks. Full run1200s only after actual prefix overlap PASS. No parameter scan or retry.',
        stimulus='Begin at op1 tile8; release only when both real mirror slots and both retirement banks fill and actual producer is blocked. Finite fatal with first blocking signals if the condition is unreachable.')
    write(OUT/'PREPARED.json',manifest)
    for name,old,new in [('testbench',ROOT/'full74/tb_graph74_freertos.sv',tb),('ddr',fixture,local)]:
        (EVIDENCE/(name+'.patch')).write_text(''.join(difflib.unified_diff(old.read_text().splitlines(True),new.read_text().splitlines(True),fromfile=str(old),tofile=str(new))))


def archive_probe():
    result=read(OUT/'probe.json')
    EVIDENCE.mkdir(exist_ok=True)
    for name in ['PREPARED.json','probe.json','probe.log','compile.json','compile.log']:
        shutil.copy2(OUT/name,EVIDENCE/name)
    write(EVIDENCE/'RESULT.json',dict(result,full74_qualified=False,soc_place_qualified=False,
        scope='CPU/FreeRTOS + actual folded C10/sharedDMA/DDR, prefix only, SIM_ONLY preload; not Full74 or physical proof'))


def decide():
    result=read(OUT/'probe.json');text=(OUT/'probe.log').read_text(errors='replace')
    match=re.search(r'CONSUMER_HOLD_BUDGET ticks=(\d+) fill=(\d+) read=(\d+) sv=(\d) sr=(\d) mv=(\d) mr=(\d) mirror_ready=([01]+) mirror_fill=(\d+) mirror_read=(\d+) nw=(\d) nr=(\d)',text)
    if result['status']!='FAIL_ACTUAL_CONSUMER_PREFIX_COVERAGE' or not match:raise RuntimeError('unexpected causal outcome')
    names=['ui_hold_ticks','retire_fill_tile','retire_read_tile','source_valid','source_ready','retire_output_valid','retire_output_ready',
           'mirror_ready_bank','mirror_fill_stripe','mirror_read_stripe','nw_req','nr_req']
    state=dict(zip(names,map(int,match.groups())))
    state['mirror_ready_bank']=match.group(8)
    decision={'status':'PAUSED_CAUSAL_PREFIX_STOP_NO_FULL74_SOC_OR_PLACE','run':result,'first_stop_state':state,
        'all_original_assertions_and_golden_retained':True,'production_rtl_changed':False,
        'proof':'One legal DDR write-channel hold begins at op1 tile8, but producer becomes idle at tile20 with only one mirror slot ready. It did not reach the required actual double-slot/producer-blocked pressure before the fixed50000UI-clock limit.',
        'limits':'This is not a numerical FAIL, a physical REJECT, or proof that all legal system stimuli cannot exercise overlap. It disproves this specific causal stimulus. Do not call the intermediate computation Full74 PASS.',
        'decision':'No further DDR ratio/hold scan, no expensive Full74 rerun, SoC synthesis, Place or Route for this candidate until the stripe-boundary producer dependency and a justified coverage contract are resolved.',
        'module_tradeoff':{'apm_delta':-256,'lut_delta':11456,'ff_delta':23765,'physical_gain':'NOT_MEASURED'}}
    write(EVIDENCE/'DECISION.json',decision);print(json.dumps(decision),flush=True)


def execute(stage):
    full.FULL=OUT;full.EVIDENCE=EVIDENCE
    if stage=='compile':return full.execute(stage)
    if stage=='run':
        if read(OUT/'probe.json')['status']!='PASS_ACTUAL_CONSUMER_PREFIX_COVERAGE_NOT_FULL74':raise RuntimeError('prefix gate failed')
        return full.execute(stage)
    manifest=full.verify_inputs()
    if sha(OUT/'obj/sim')!=read(OUT/'compile.json')['sim_sha256']:raise RuntimeError('compiled identity')
    log=OUT/'probe.log'
    if log.exists():raise RuntimeError('one bounded causal probe only')
    command=manifest['runtime_command'][:];command[command.index('1200s')]='200s';command.append('+COVERAGE_PROBE_ONLY')
    start=time.monotonic()
    with log.open('wb') as stream:
        try:code=subprocess.run(command,stdout=stream,stderr=subprocess.STDOUT,cwd=OUT,timeout=220).returncode
        except subprocess.TimeoutExpired:code=None
    text=log.read_text(errors='replace')
    passed=code==0 and 'CONSUMER_PRESSURE_PREFIX_PASS_NOT_FULL74' in text
    result={'status':'PASS_ACTUAL_CONSUMER_PREFIX_COVERAGE_NOT_FULL74' if passed else 'FAIL_ACTUAL_CONSUMER_PREFIX_COVERAGE',
        'exit_code':code,'seconds':round(time.monotonic()-start,3),'command':command,'log_sha256':sha(log)}
    write(OUT/'probe.json',result);archive_probe();print(json.dumps(result),flush=True)
    if not passed:raise RuntimeError('causal prefix probe failed; no Full74 or EDA')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage',choices=['prepare','compile','probe','run','decide'])
    args=parser.parse_args()
    if args.stage in ['prepare','decide']:globals()[args.stage]()
    else:execute(args.stage)
