"""Bounded prefix-op1 retirement lifecycle proof; not a Full74 gate bypass."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from run_c10_boot_placement import REPO,read,write,sha
from run_c10_sd_cpu import wsl
from modelsim_result_gate import result_gate

ROOT=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/folded_mac_feedback_r1')
OUT=ROOT/'retirement_protocol_r1'
EVIDENCE=REPO/'evidence/C10_RETIREMENT_CADENCE_20261030'
MARKER='RETIREMENT_CADENCE_PASS'


def prepare():
    original=read(ROOT/'full74/PREPARED.json')
    lookup={Path(p).name:Path(p) for p in original['rtl_inputs_sha256']}
    fabric=lookup['p125_graph74_fabric.sv'];pixels=lookup['p125_retire_pixels.sv']
    tb=REPO/'evidence/c10_freertos_sim_only_20261029_r13/tb_graph74_freertos.sv'
    for p in [fabric,pixels]:
        if sha(p)!=original['rtl_inputs_sha256'][str(p)]:raise RuntimeError('qualified retirement RTL changed')
    OUT.mkdir(exist_ok=False)
    pool=fabric.read_text().split('module p125_retirement_storage_pool(')
    monitor=tb.read_text().split('module p125_retire_bank_pair_monitor(')
    if len(pool)!=2 or len(monitor)!=2:raise RuntimeError('unambiguous module extraction required')
    (OUT/'pool.sv').write_text('module p125_retirement_storage_pool('+pool[1].split('endmodule')[0]+'endmodule\n')
    (OUT/'monitor.sv').write_text('module p125_retire_bank_pair_monitor('+monitor[1].split('endmodule')[0]+'endmodule\n')
    shutil.copy2(ROOT/'full74/silu.mem',OUT/'silu.mem')
    sources=[pixels,OUT/'pool.sv',OUT/'monitor.sv',REPO/'tests/tb_c10_retirement_cadence.sv']
    write(OUT/'PREPARED.json',{'status':'PREPARED_NOT_PASS','source_sha256':{str(p):sha(p) for p in sources},
        'original_fabric_sha256':sha(fabric),'original_tb_sha256':sha(tb),'silu_sha256':sha(OUT/'silu.mem'),
        'scope':'Actual prefix-op1 retirement PIXELS25600 MODE1 and actual paired pool; synthetic legal source cadence144/288 and consumer backpressure, no Compute/DDR/CPU/NPU Full74 qualification.',
        'assertions':'Original bank-pair runtime data/physical ports/collision/hold checks unchanged. Global Full74 report is not called because this test covers phase0 region1 only; explicit local coverage is required. Original Full74 assertions/results remain unchanged.',
        'budget':'At most120s per tool stage,1.2M clocks overall; no PDS or Full74 initiated.'})
    print('PREPARED_PREFIX_RETIREMENT_PROTOCOL_NOT_FULL74',flush=True)


def identity():
    prepared=read(OUT/'PREPARED.json')
    for p,digest in prepared['source_sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('source changed '+p)
    return prepared


def repair_tb():
    prepared=read(OUT/'PREPARED_before_tb_compile_fix.json')
    tb=REPO/'tests/tb_c10_retirement_cadence.sv'
    previous=(OUT/'failed_compile_tb.sv').read_text()
    old=" wire[4:0][3:0][65:0]pool_wd={792'd0,wd,264'd0},pool_lrd,pool_hrd;"
    new=" wire[4:0][3:0][65:0]pool_wd={792'd0,wd,264'd0};\n wire[4:0][3:0][65:0]pool_lrd,pool_hrd;"
    if sha(OUT/'failed_compile_tb.sv')!=prepared['source_sha256'][str(tb)] or previous.replace(old,new)!=tb.read_text():
        raise RuntimeError('compile repair changed more than declaration syntax')
    prepared['source_sha256'][str(tb)]=sha(tb)
    prepared['first_compile_failure']='ModelSim2020.4 rejected mixed packed-array net declaration assignment; split declarations only. Failed source/log retained.'
    write(OUT/'PREPARED.json',prepared)


def repair_reset():
    prepared=read(OUT/'PREPARED_before_reset_order_fix.json')
    tb=REPO/'tests/tb_c10_retirement_cadence.sv'
    previous=(OUT/'failed_reset_tb.sv').read_text()
    old="  allow_errors=0;s_mask=32'hffffffff;reset_case();"
    new="  s_mask=32'hffffffff;reset_case();allow_errors=0;"
    if sha(OUT/'failed_reset_tb.sv')!=prepared['source_sha256'][str(tb)] or previous.replace(old,new)!=tb.read_text():
        raise RuntimeError('reset repair changed more than observer enable ordering')
    prepared['source_sha256'][str(tb)]=sha(tb)
    prepared['reset_negative_tb_fix']='Keep expected-error observation open until reset has actually cleared sticky protocol_error; all four cadence cases already passed. No DUT or data assertion change.'
    write(OUT/'PREPARED.json',prepared)


def repair_metric():
    prepared=read(OUT/'PREPARED_before_metric_sample_fix.json')
    tb=REPO/'tests/tb_c10_retirement_cadence.sv'
    old=(OUT/'failed_metric_tb.sv').read_text()
    if sha(OUT/'failed_metric_tb.sv')!=prepared['source_sha256'][str(tb)] or old.replace(
            'wait(done);@(negedge clk);','wait(done);@(negedge clk);#1;')!=tb.read_text():
        raise RuntimeError('metric repair changed more than snapshot scheduling')
    prepared['source_sha256'][str(tb)]=sha(tb)
    prepared['metric_snapshot_fix']='Wait1ns after negedge before reading monitor counters. Original cross-tool data/coverage agree, checks differed by1 because the unchanged monitor increments on that same negedge. Earlier source/results retained.'
    write(OUT/'PREPARED.json',prepared)


def step(out,name,command,marker=None):
    log=out/(name+'.log')
    if log.exists():raise RuntimeError('immutable diagnostic result')
    start=time.monotonic()
    with log.open('wb') as stream:
        try:code=subprocess.run(list(map(str,command)),cwd=out,stdout=stream,stderr=subprocess.STDOUT,timeout=120).returncode
        except subprocess.TimeoutExpired:code=None
    text=log.read_text(errors='replace')
    passed=code==0 and (marker is None or marker in text and (out/'qualification.done').read_text().strip()==MARKER)
    row={'status':'PASS' if passed else 'FAIL','seconds':round(time.monotonic()-start,3),
         'exit_code':code,'command':list(map(str,command)),'log_sha256':sha(log)}
    write(out/(name+'.json'),row)
    print(json.dumps(row),flush=True)
    if not passed:raise RuntimeError('retirement diagnostic failed '+str(log))


def simulate(tool):
    manifest=identity();sources=list(manifest['source_sha256'])
    out=OUT/('modelsim_r4' if tool=='modelsim' else 'verilator_r2');out.mkdir(exist_ok=False);shutil.copy2(OUT/'silu.mem',out/'silu.mem')
    if tool=='modelsim':
        model=Path('A:/modletech64_2020.4/win64');ini=out/'modelsim.ini'
        ini.write_text('[Library]\nwork = '+(out/'work').as_posix()+'\n')
        step(out,'library',[model/'vlib.exe','work'])
        step(out,'compile',[model/'vlog.exe','-sv','-modelsimini',ini,*sources])
        step(out,'simulate',[model/'vsim.exe','-batch','-modelsimini',ini,'-onfinish','stop',
            'work.tb_c10_retirement_cadence','-do',result_gate(MARKER,out/'qualification.done')],MARKER)
    else:
        step(out,'compile',['wsl','-d','Ubuntu-A','--','verilator','--binary','--timing','-Wno-fatal',
            '--top-module','tb_c10_retirement_cadence','-j','4','--Mdir',wsl(out/'obj'),'-o','sim',*[wsl(p) for p in sources]])
        step(out,'simulate',['wsl','-d','Ubuntu-A','--cd',wsl(out),'--','./obj/sim'],MARKER)


def archive():
    prepared=identity();EVIDENCE.mkdir(exist_ok=True)
    tools={}
    for name in ['modelsim','verilator']:
        out=OUT/('modelsim_r4' if name=='modelsim' else 'verilator_r2');row=read(out/'simulate.json')
        text=(out/'simulate.log').read_text(errors='replace')
        matches=re.findall(r'RETIRE_CADENCE_CASE gap=(\d+) consumer_hold=(\d+) outputs=(\d+) accepted=(\d+) overlap=(\d+) hold=(\d+) checks=(\d+) stalls=(\d+)',text)
        if row['status']!='PASS' or len(matches)!=4:raise RuntimeError('missing complete directed result')
        cases=[dict(zip(['gap','consumer_hold','outputs','accepted','overlap','hold','checks','stalls'],map(int,values))) for values in matches]
        tools[name]={'run':row,'cases':cases}
        for p in [*out.glob('*.json'),*out.glob('*.log')]:shutil.copy2(p,EVIDENCE/(name+'_'+p.name))
    if tools['modelsim']['cases']!=tools['verilator']['cases']:raise RuntimeError('cross-tool mismatch')
    for name in ['PREPARED.json','pool.sv','monitor.sv']:shutil.copy2(OUT/name,EVIDENCE/name)
    failures={}
    for name in ['modelsim','modelsim_r2','modelsim_r3','verilator']:
        source=OUT/name;target=EVIDENCE/'earlier_failures'/name
        target.mkdir(parents=True,exist_ok=True)
        for p in [*source.glob('*.json'),*source.glob('*.log')]:
            shutil.copy2(p,target/p.name)
            if sha(p)!=sha(target/p.name):raise RuntimeError('failure archive mismatch')
            failures[str(p.relative_to(OUT))]=sha(p)
    for pattern in ['failed_*_tb.sv','PREPARED_before_*.json']:
        for p in OUT.glob(pattern):
            target=EVIDENCE/'earlier_failures'/p.name;shutil.copy2(p,target)
            if sha(p)!=sha(target):raise RuntimeError('failure source archive mismatch')
            failures[p.name]=sha(p)
    record={'status':'PASS_PREFIX_RETIREMENT_CADENCE_AND_BACKPRESSURE_NOT_FULL74',
        'scope':prepared['scope'],'tools':tools,'source_sha256':prepared['source_sha256'],
        'original_assertions_unchanged':True,'original_full74_result':'FAIL_COVERAGE_RETAINED',
        'soc_synthesis_qualified':False,'place_route_qualified':False,'preserved_earlier_failures_sha256':failures,
        'decision':'Retirement overlap remains legal under slower producer cadence when its actual consumer is held. DDR-average stalls were not proof that this exact interface was stalled. No global gate bypass.'}
    write(OUT/'RESULT.json',record);write(EVIDENCE/'RESULT.json',record)
    print(record['status'],flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage',choices=['prepare','repair_tb','repair_reset','repair_metric','modelsim','verilator','archive'])
    args=parser.parse_args()
    {'prepare':prepare,'repair_tb':repair_tb,'repair_reset':repair_reset,'repair_metric':repair_metric,'modelsim':lambda:simulate('modelsim'),'verilator':lambda:simulate('verilator'),'archive':archive}[args.stage]()
