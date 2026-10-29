"""Reproducible instance-table folding of the frozen Compute, in isolation."""
import argparse
import difflib
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from modelsim_result_gate import result_gate
from run_c10_boot_placement import REPO,PDS,read,sha,write
from run_c10_sd_cpu import wsl

ROOT=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/folded_mac_feedback_r1')
OUT=ROOT/'compute'
EVIDENCE=REPO/'evidence/C10_FOLDED_MAC_FEEDBACK_20261030'
BASE=ROOT.parent/'capture_fanout_r1/soc_synth_initialized/P125AdaptiveCompute.sv'
CELL=REPO/'tests/rtl/c10_folded_mac2.sv'
RTL=REPO/'third_party/p125-npu/rtl/p125_npu_c10_20261028'
VENDOR=Path('A:/pango/PDS_2025.2-ads/arch/vendor/pango/verilog/simulation/GTP_APM_E2.v')


def prepare():
    if read(ROOT/'SYNTHESIS.json')['status']!='PASS_CELL_RESOURCE_SCREEN_NOT_SOC':raise RuntimeError('module gate')
    if sha(BASE)!='356cb5a2d27123e9c17b4c12be53ab80f30015f31383d393ed5d55337559f5f7':raise RuntimeError('frozen compute changed')
    OUT.mkdir(exist_ok=False)
    original=BASE.read_text();text=original
    pattern=r'  bbl_mac2_s8_exact #\(\n    \.SNAPSHOT_COMMITTED\(1\)\n  \) (pair(?:_\d+)?) \(\n(.*?)\n  \);\n'
    blocks=list(re.finditer(pattern,original,re.S))
    if len(blocks)!=512:raise RuntimeError('expected exact512 MAC instances')
    table=[]
    for i,block in enumerate(blocks):
        if block[1]!=('pair' if i==0 else 'pair_'+str(i)):raise RuntimeError('instance order')
        ports=dict(re.findall(r'\.(\w+)\s*\(([^()]*)\)',block[2]))
        if set(ports)!={'clk','rst_n','feed','first','a0','a1','b0','b1','s0','s1','canonical0','canonical1'} or ports['a0']!=ports['a1'] or ports['s0'] or ports['s1']:
            raise RuntimeError('MAC wiring contract changed')
        table.append(ports)
    replacements={};pairs=[]
    for i,a in enumerate(table):
        if (i//8)%2:continue
        j=i+8;b=table[j]
        if any(a[p]!=b[p] for p in ['clk','rst_n','feed','first','b0','b1']):raise RuntimeError('two rows do not share clock/feed/B')
        replacement='''  c10_folded_mac2 fold_%d (
    .clk(%s),.rst_n(%s),.in_valid(%s),.first(%s),.in_ready(),.busy(),
    .a_row0(%s),.a_row1(%s),.b_col0(%s),.b_col1(%s),
    .canonical({%s,%s,%s,%s})
  );
'''%(i,a['clk'],a['rst_n'],a['feed'],a['first'],a['a0'],b['a0'],a['b0'],a['b1'],b['canonical1'],b['canonical0'],a['canonical1'],a['canonical0'])
        replacements[i]=replacement;replacements[j]=''
        pairs.append({'original_instances':[i,j],'row_a':[a['a0'],b['a0']],'shared_b':[a['b0'],a['b1']], 'outputs':[a['canonical0'],a['canonical1'],b['canonical0'],b['canonical1']]})
    for i in reversed(range(512)):
        block=blocks[i];text=text[:block.start()]+replacements[i]+text[block.end():]
    old_ready="  wire         io_inReady_0 = state == 2'h1 & ~reset;"
    new_ready="  reg fold_wait;\n  wire         io_inReady_0 = state == 2'h1 & ~reset & ~fold_wait;\n  always @(posedge clock) if(reset) fold_wait<=0; else fold_wait<=io_inValid & io_inReady_0;"
    old_delay="else if (_GEN_0 & delay == 2'h2)";new_delay="else if (_GEN_0 & delay == 2'h3)"
    if text.count(old_ready)!=1 or text.count(old_delay)!=1:raise RuntimeError('controller anchor changed')
    text=text.replace(old_ready,new_ready).replace(old_delay,new_delay)
    # Prove the generated source differs only in this validated instance table
    # and the explicit feed spacing / one extra drain edge.
    reverse=text.replace(new_ready,old_ready).replace(new_delay,old_delay)
    for i in reversed(range(512)):
        if replacements[i]:
            if reverse.count(replacements[i])!=1:raise RuntimeError('unaccounted replacement')
            reverse=reverse.replace(replacements[i],blocks[i][0]+blocks[i+8][0],1)
    old_without_blocks=re.sub(pattern,'',original,flags=re.S)
    reversed_without_blocks=re.sub(pattern,'',reverse,flags=re.S)
    if old_without_blocks!=reversed_without_blocks:raise RuntimeError('unaccounted non-instance change')
    (OUT/'P125AdaptiveCompute.sv').write_text(text)
    (OUT/'baseline.sv').write_text(original.replace('module P125AdaptiveCompute(','module P125AdaptiveComputeRef('))
    tb=(REPO/'tests/tb_c10_serial_retire.sv').read_text()
    assertion='    if(!reset && dut.shadowValid && (dut.fire || cr[1]))\n      $fatal(1,"accumulator ownership violation");\n'
    if tb.count(assertion)!=1:raise RuntimeError('old serial-specific assertion changed')
    tb=tb.replace(assertion,'    if(!reset && dut.fold_wait && dut.fire) $fatal(1,"folded input accepted too soon");\n')
    tb=tb.replace('module tb_c10_serial_retire;','module tb_c10_folded_compute;\n  GTP_GRS GRS_INST(.GRS_N(1\'b1));')
    tb=tb.replace('SERIAL_RETIRE_PASS','C10_FOLDED_COMPUTE_PASS')
    (OUT/'tb.sv').write_text(tb)
    (EVIDENCE/'compute.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True),text.splitlines(True),fromfile='frozen_compute',tofile='isolated_folded_compute')))
    write(OUT/'PREPARED.json',{'status':'PREPARED_NOT_VERIFIED','baseline_sha256':sha(BASE),'candidate_sha256':sha(OUT/'P125AdaptiveCompute.sv'),'cell_sha256':sha(CELL),'tb_sha256':sha(OUT/'tb.sv'),
       'verified_instance_pairs':pairs,'non_instance_reverse_check':True,'control_changes':['input feed at most every2cycles','delay==3 instead2 before shadow snapshot'],
       'unchanged':'All modes/M/N/K, output ordering/tag/mask/quantization, shadow buffers, retirement overlap, DMA/DDR/firmware interfaces; no existing phase sharing counted as new saving.',
       'budget':'Directed120s; module synthesis600s; only qualified mapping permits Full74; no SoC/Place from cell estimates.'})
    print('PREPARED_EXACT_256_VALIDATED_TWO_ROW_GROUPS',flush=True)


def run(out,name,cmd,budget):
    log=out/(name+'.log')
    if log.exists():raise RuntimeError('do not repeat '+str(log))
    start=time.monotonic()
    with log.open('wb') as stream:
        try:code=subprocess.run([str(t) for t in cmd],cwd=out,stdout=stream,stderr=subprocess.STDOUT,timeout=budget).returncode
        except subprocess.TimeoutExpired:code=None
    record={'status':'PASS_PROCESS_ONLY' if code==0 else 'FAIL','exit_code':code,'seconds':round(time.monotonic()-start,3),'command':[str(t) for t in cmd],'log_sha256':sha(log)}
    write(out/(name+'.json'),record)
    if code!=0:raise RuntimeError('step failed '+str(log))
    return record


def repair_declaration_order():
    source=OUT/'P125AdaptiveCompute.sv'
    old="  reg fold_wait;\n  always @(posedge clock) if(reset) fold_wait<=0; else fold_wait<=fire;\n  wire         io_inReady_0 = state == 2'h1 & ~reset & ~fold_wait;"
    new="  reg fold_wait;\n  wire         io_inReady_0 = state == 2'h1 & ~reset & ~fold_wait;\n  always @(posedge clock) if(reset) fold_wait<=0; else fold_wait<=io_inValid & io_inReady_0;"
    text=source.read_text()
    if text.count(old)!=1:raise RuntimeError('expected first-attempt declaration error only')
    shutil.copy2(source,OUT/'directed/failed_compute.sv')
    source.write_text(text.replace(old,new))
    record=read(OUT/'PREPARED.json')
    record['compile_repair']={'cause':'Procedural forward reference to later explicit wire fire is rejected by ModelSim.',
        'failed_source_sha256':sha(OUT/'directed/failed_compute.sv'),
        'failed_log_sha256':sha(OUT/'directed/compile.log'),
        'change':'Declare ready before the process and use the identical io_inValid & io_inReady_0 expression.'}
    record['candidate_sha256']=sha(source)
    write(OUT/'PREPARED.json',record)
    (EVIDENCE/'compute.patch').write_text(''.join(difflib.unified_diff(BASE.read_text().splitlines(True),source.read_text().splitlines(True),fromfile='frozen_compute',tofile='isolated_folded_compute')))
    shutil.copy2(OUT/'directed/compile.log',EVIDENCE/'compute_compile_r1_failed.log')


def directed():
    out=OUT/'directed_r2';out.mkdir(exist_ok=False)
    model=Path('A:/modletech64_2020.4/win64')
    ini=out/'modelsim.ini';ini.write_text('[Library]\nwork = '+(out/'work').as_posix()+'\n')
    sources=[OUT/'baseline.sv',OUT/'P125AdaptiveCompute.sv',CELL,RTL/'bbl_mac2_s8_exact.sv',RTL/'bbl_mac2_s8_apm.sv',VENDOR,VENDOR.parent/'GTP_GRS.v',OUT/'tb.sv']
    rows=[run(out,'library',[model/'vlib.exe','work'],120),
        run(out,'compile',[model/'vlog.exe','-sv','-modelsimini',ini]+sources,120),
        run(out,'simulate',[model/'vsim.exe','-batch','-modelsimini',ini,'-onfinish','stop','work.tb_c10_folded_compute','-do',result_gate('C10_FOLDED_COMPUTE_PASS',out/'qualification.done')],120)]
    if 'C10_FOLDED_COMPUTE_PASS comparisons=416' not in (out/'simulate.log').read_text(errors='replace'):raise RuntimeError('full compute numeric gate')
    result={'status':'PASS_DIRECTED_FULL_COMPUTE_TRANSACTION_EQUIVALENT','steps':rows,'inputs_sha256':{str(p):sha(p) for p in sources},'scope':'3modes,K1/2/33/2304,partial shapes,all416 output beats/tag/mask/order,backpressure,reset midfeed and blocked retirement; exact vendor APM model; not Full74.'}
    write(OUT/'DIRECTED.json',result);write(EVIDENCE/'COMPUTE_DIRECTED.json',result)
    shutil.copy2(out/'simulate.log',EVIDENCE/'compute_directed.log')
    print(json.dumps({'status':result['status'],'steps_seconds':[r['seconds'] for r in rows]}),flush=True)


def synth():
    qualified=read(OUT/'DIRECTED.json')
    for path,digest in qualified['inputs_sha256'].items():
        if sha(Path(path))!=digest:raise RuntimeError('tested input changed')
    out=OUT/'module_synth';out.mkdir(exist_ok=False)
    fdc=out/'npu50.fdc';fdc.write_text('create_clock -name npu_clk_50 -period 20 [get_ports clock]\n')
    files=[OUT/'P125AdaptiveCompute.sv',CELL,RTL/'bbl_mac2_s8_exact.sv',RTL/'bbl_mac2_s8_apm.sv']
    script=out/'run.tcl'
    script.write_text('''create_project {%s} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
%s
add_constraint {%s}
set_option -options {top_module P125AdaptiveCompute top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 9
save_project
exit
'''%((out/'compute.pds').as_posix(),'\n'.join('add_design {'+p.as_posix()+'} -library work' for p in files),fdc.as_posix()))
    record=run(out,'pds',[PDS,'-file',script],600)
    text=(out/'pds.log').read_text(errors='replace');resources={}
    for key,pattern in [('lut',r'Total LUTs:\s+(\d+)'),('lutram',r'LUTs as dram:\s+(\d+)'),('ff',r'Total Registers:\s+(\d+)'),('drm',r'Total DRMs =\s+([\d.]+)'),('apm',r'Total APMs =\s+([\d.]+)')]:
        values=re.findall(pattern,text)
        if values:resources[key]=float(values[-1])
    baseline=read(ROOT.parent/'capture_fanout_r1/positive_synth/RESULT.json')['resources']
    good='Process "Synthesize" done.' in text and resources.get('apm',1e9)<=259 and resources.get('drm')==0 and resources.get('lut',1e9)<=baseline['lut']+20000 and resources.get('ff',1e9)<=baseline['ff']+40000
    result={'status':'PASS_MODULE_MAPPING_ELIGIBLE_FULL74' if good else 'REJECT_MODULE_MAPPING','resources':resources,'baseline':baseline,'deltas':{k:v-baseline[k] for k,v in resources.items()},'run':record,'candidate_sha256':sha(OUT/'P125AdaptiveCompute.sv'),'cell_sha256':sha(CELL),'scope':'FULL_COMPUTE_MODULE_NOT_SOC_OR_PLACE'}
    write(OUT/'SYNTHESIS.json',result);write(EVIDENCE/'COMPUTE_SYNTHESIS.json',result)
    shutil.copy2(out/'pds.log',EVIDENCE/'compute_synthesis.log')
    for p in (out/'prj_tasks/syn_1/synthesize').glob('*.snr'):shutil.copy2(p,EVIDENCE/('compute_'+p.name))
    print(json.dumps(result),flush=True)


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('stage',choices=['prepare','repair','directed','synth']);args=ap.parse_args()
    {'prepare':prepare,'repair':repair_declaration_order,'directed':directed,'synth':synth}[args.stage]()
