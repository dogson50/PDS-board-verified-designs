"""One isolated drained-accumulator retirement candidate, fixed-source transform."""
import argparse
import difflib
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from modelsim_result_gate import result_gate
from run_c10_boot_placement import REPO, PDS, TOP, read, sha, write

ROOT=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/serial_retire_r1')
BASE=ROOT.parent/'capture_fanout_r1/soc_synth_initialized/P125AdaptiveCompute.sv'
RTL=REPO/'third_party/p125-npu/rtl/p125_npu_c10_20261028'
EVIDENCE=REPO/'evidence/C10_SERIAL_RETIRE_20261029'


def prepare():
    if sha(BASE)!='356cb5a2d27123e9c17b4c12be53ab80f30015f31383d393ed5d55337559f5f7':
        raise RuntimeError('frozen source changed')
    if ROOT.exists() and any(ROOT.iterdir()):
        previous=read(ROOT/'CANDIDATE.json')
        if sha(ROOT/'P125AdaptiveCompute.sv')!=previous['candidate_sha256']:
            raise RuntimeError('untracked candidate change')
        history=ROOT/'prepare_r1';history.mkdir(exist_ok=False)
        for name in ('P125AdaptiveCompute.sv','CANDIDATE.json','tb.sv'):
            shutil.copy2(ROOT/name,history/name)
    ROOT.mkdir(exist_ok=True)
    EVIDENCE.mkdir(exist_ok=True)
    original=BASE.read_text(encoding='utf-8')
    text=original
    assignments=re.findall(r'^      (shadow_\d+_\d+) <= (_pair(?:_\d+)?_s[01]);\n',text,re.M)
    declarations=re.findall(r'^  reg  \[31:0\]  (shadow_\d+_\d+);\n',text,re.M)
    if len(assignments)!=1024 or set(declarations)!={n for n,_ in assignments}:
        raise RuntimeError('snapshot structure changed')
    bindings=dict(assignments)
    old='  wire         io_cmdReady_0 = _io_idle_T & io_cmdLegal_0 & ~reset;'
    new='  wire         io_cmdReady_0 = _io_idle_T & io_cmdLegal_0 & ~reset & ~shadowValid;'
    if text.count(old)!=1: raise RuntimeError('ready structure changed')
    text=text.replace(old,new)
    declaration='  reg          shadowValid;\n'
    if text.count(declaration)!=1: raise RuntimeError('valid declaration changed')
    text=text.replace(declaration,'').replace(new,declaration+new)
    text=re.sub(r'^  reg  \[31:0\]  (shadow_\d+_\d+);\n',
                lambda m:'  wire [31:0]  '+m[1]+' = '+bindings[m[1]]+';\n',text,flags=re.M)
    text=re.sub(r'^      shadow_\d+_\d+ <= _pair(?:_\d+)?_s[01];\n','',text,flags=re.M)
    reverse=text.replace(new,old)
    reverse=reverse.replace(declaration,'').replace('  reg  [15:0]  shadowTag;',declaration+'  reg  [15:0]  shadowTag;')
    reverse=re.sub(r'^  wire \[31:0\]  (shadow_\d+_\d+) = _pair(?:_\d+)?_s[01];\n',
                   lambda m:'  reg  [31:0]  '+m[1]+';\n',reverse,flags=re.M)
    anchor='    else begin\n      shadowMask_0_0 <='
    if reverse.count(anchor)!=1: raise RuntimeError('mask capture structure changed')
    reverse=reverse.replace(anchor,'    else begin\n'+''.join('      '+n+' <= '+v+';\n' for n,v in assignments)+'      shadowMask_0_0 <=')
    if reverse!=original: raise RuntimeError('unaccounted RTL changes')
    (ROOT/'P125AdaptiveCompute.sv').write_text(text)
    (ROOT/'baseline.sv').write_text(original.replace('module P125AdaptiveCompute(', 'module P125AdaptiveComputeRef('))
    shutil.copy2(REPO/'tests/tb_c10_serial_retire.sv',ROOT/'tb.sv')
    (EVIDENCE/'candidate.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True),text.splitlines(True),fromfile='frozen_compute',tofile='serial_retire')))
    record={'status':'PREPARED_NOT_VERIFIED','single_change':'Serialize command acceptance until all32 retirement beats accepted; snapshot aliases read stable drained APM state.',
            'baseline':str(BASE),'baseline_sha256':sha(BASE),'candidate_sha256':sha(ROOT/'P125AdaptiveCompute.sv'),
            'testbench_sha256':sha(ROOT/'tb.sv'),'reverse_transform_exact':True,'snapshot_aliases':bindings,
            'expected_deltas':{'mapped_shadow_ff':-27648,'drm':0,'ddr_bytes':0,'apm':0},
            'cost':'Lose feed/retire overlap: at most32 accepted beats plus consumer stalls per tile; command-ready backpressure propagates to existing frontend.',
            'lifetime':'Final feed enters local register, APM product and accumulator, exact correction commits during existing drain. While shadowValid, no new command/feed is accepted. Reset discards pending results.',
            'risk':'APM-to-retirement-mux path loses snapshot pipeline; placement and setup must be measured. No free claim of congestion or DRM improvement.',
            'stop':'Any mismatch/unstable stalled output/reset ghost => FAIL. Module synth >10min, added DRM/APM, <25000 FF saving or >5% LUT growth => reject/diagnose before Full74.'}
    write(ROOT/'CANDIDATE.json',record);write(EVIDENCE/'CANDIDATE.json',record)
    print('PREPARED_SERIAL_RETIRE',flush=True)


def simulate(label):
    model=Path('A:/modletech64_2020.4/win64')
    out=ROOT/label;out.mkdir(exist_ok=False)
    shutil.copy2(REPO/'tests/tb_c10_serial_retire.sv',out/'tb.sv')
    ini=out/'modelsim.ini';ini.write_text('[Library]\nwork = '+(out/'work').as_posix()+'\n')
    commands=[('vlib',[model/'vlib.exe','work']),
              ('compile',[model/'vlog.exe','-sv','-modelsimini',ini,'+define+VERILATOR',ROOT/'baseline.sv',ROOT/'P125AdaptiveCompute.sv',RTL/'bbl_mac2_s8_exact.sv',RTL/'bbl_mac2_s8_apm.sv',out/'tb.sv']),
              ('simulate',[model/'vsim.exe','-batch','-modelsimini',ini,'-onfinish','stop','work.tb_c10_serial_retire','-do',result_gate('SERIAL_RETIRE_PASS',out/'qualification.done')])]
    rows=[]
    for stage,command in commands:
        start=time.monotonic();log=out/(stage+'.log')
        with log.open('wb') as stream:
            code=subprocess.run([str(v) for v in command],cwd=out,stdout=stream,stderr=subprocess.STDOUT,timeout=90).returncode
        rows.append({'stage':stage,'exit_code':code,'seconds':round(time.monotonic()-start,3),'command':[str(v) for v in command],'log_sha256':sha(log)})
        write(out/'RESULT.json',{'status':'RUNNING_OR_FAIL','stages':rows})
        if code: raise RuntimeError(log.read_text(errors='replace')[-2400:])
    text=(out/'simulate.log').read_text(errors='replace')
    passed='SERIAL_RETIRE_PASS comparisons=416' in text and (out/'qualification.done').exists()
    record={'status':'PASS_TRANSACTION_EQUIVALENT_NOT_CYCLE_EXACT' if passed else 'FAIL','stages':rows,
            'candidate_sha256':sha(ROOT/'P125AdaptiveCompute.sv'),'testbench_sha256':sha(out/'tb.sv'),
            'scope':'All3modes,K1/2/33/2304,partial shapes,signed24 overflow,independent backpressure,reset midfeed and blocked output; frozen graph74 accumulate/defer premise retained.',
            'markers':[l for l in text.splitlines() if 'SERIAL_RETIRE_PASS comparisons=' in l],
            'mac_model':'PRODUCTION_BEHAVIORAL_APM_NOT_VENDOR_PRIMITIVE'}
    write(out/'RESULT.json',record);write(EVIDENCE/'DIRECTED.json',record)
    shutil.copy2(out/'simulate.log',EVIDENCE/'directed.log')
    print(json.dumps(record),flush=True)
    if not passed: raise RuntimeError('missing qualification')


def synth(archive_only=False):
    if not read(EVIDENCE/'DIRECTED.json')['status'].startswith('PASS_'): raise RuntimeError('functional gate incomplete')
    out=ROOT/'module_synth'
    if archive_only:
        log=out/'pds.log'
        if 'Process "Synthesize" done.' not in log.read_text(errors='replace'): raise RuntimeError('incomplete PDS log')
        return archive_synth(out,None,None)
    out.mkdir(exist_ok=False)
    fdc=out/'compute.fdc';fdc.write_text('create_clock -name npu_clk_50 -period 20 [get_ports clock]\n')
    designs='\n'.join('add_design {'+p.as_posix()+'} -library work' for p in [ROOT/'P125AdaptiveCompute.sv',RTL/'bbl_mac2_s8_exact.sv',RTL/'bbl_mac2_s8_apm.sv'])
    script=out/'run.tcl'
    script.write_text('''create_project {%s} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
%s
add_constraint {%s}
set_option -options {top_module P125AdaptiveCompute top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 10
save_project
exit
'''%((out/'compute.pds').as_posix(),designs,fdc.as_posix()))
    start=time.monotonic()
    with (out/'pds.log').open('wb') as stream:
        code=subprocess.run([str(PDS),'-file',str(script)],cwd=out,stdout=stream,stderr=subprocess.STDOUT,timeout=660).returncode
    return archive_synth(out,code,round(time.monotonic()-start,3))


def archive_synth(out,code,seconds):
    text=(out/'pds.log').read_text(errors='replace');resources={}
    for key,pattern in [('lut',r'Total LUTs:\s+(\d+)'),('lutram',r'LUTs as dram:\s+(\d+)'),('ff',r'Total Registers:\s+(\d+)'),('drm',r'Total DRMs =\s+([\d.]+)'),('apm',r'Total APMs =\s+([\d.]+)')]:
        values=re.findall(pattern,text)
        if values:resources[key]=float(values[-1])
    baseline=read(ROOT.parent/'capture_fanout_r1/positive_synth/RESULT.json')['resources']
    vm=out/'prj_tasks/syn_1/synthesize/P125AdaptiveCompute_syn.vm'
    from analyze_c10_interconnect import modules,cells
    primitive=cells(modules(vm,['P125AdaptiveCompute'])['P125AdaptiveCompute']) if vm.exists() else []
    shadow_ff=sum(c['kind'].startswith('GTP_DFF') and bool(re.match(r'shadow_\d+_\d+',c['instance'])) for c in primitive)
    completed='Process "Synthesize" done.' in text and vm.exists() and 'Memory alloc failed' not in text
    gate=code in (0,None) and completed and resources.get('drm')==0 and resources.get('apm')==515 and resources.get('ff',1e9)<=baseline['ff']-25000 and resources.get('lut',1e9)<=baseline['lut']*1.05 and shadow_ff==0
    elapsed=re.findall(r'Action from compile to synthesize: Total Real Time elapsed is (.+)',text)
    record={'status':'PASS_MODULE_MAPPING_ELIGIBLE_FULL74' if gate else 'REJECT_OR_DIAGNOSE_MODULE_MAPPING','seconds':seconds,'tool_elapsed':elapsed[-1] if elapsed else None,
            'exit_code':code,'tool_completion_log':completed,'postprocess_recovery':code is None,'resources':resources,'baseline_resources':baseline,'deltas':{k:v-baseline[k] for k,v in resources.items()},
            'mapped_shadow_ff':shadow_ff,'candidate_sha256':sha(ROOT/'P125AdaptiveCompute.sv'),'log_sha256':sha(out/'pds.log'),
            'vm':{'path':str(vm),'sha256':sha(vm) if vm.exists() else None},'scope':'MODULE_SYNTHESIS_NOT_WHOLE_SOC_OR_PLACE'}
    write(out/'RESULT.json',record);write(EVIDENCE/'MODULE_SYNTHESIS.json',record)
    print(json.dumps(record),flush=True)


def soc_synth():
    module=read(ROOT/'module_synth/RESULT.json')
    full=read(ROOT/'full74_r2/RESULT.json')
    text=(ROOT/'full74_r2/run.log').read_text(errors='replace')
    marker=re.search(r'^PASS P125_CPU74 (.+)$',text,re.M)
    counts=dict(re.findall(r'(\w+)=(\d+)',marker[1])) if marker else {}
    required={'ops':'74','conv':'63','detections':'4','verified_bytes':'17555200','source_oracle_preloaded':'0','full74_function':'1','useful':'4371456000'}
    if module['status']!='PASS_MODULE_MAPPING_ELIGIBLE_FULL74' or full['status']!='PASS' or any(counts.get(k)!=v for k,v in required.items()) or full['sha256']!=sha(ROOT/'P125AdaptiveCompute.sv'):
        raise RuntimeError('same-source functional/resource gate incomplete')
    baseline=read(BASE.parent/'RESULT.json')
    for row in baseline['inputs']+baseline['rom_inputs']:
        if sha(Path(row['path']))!=row['sha256']:raise RuntimeError('frozen input changed')
    out=ROOT/'soc_synth_initialized';out.mkdir(exist_ok=False)
    local=out/'P125AdaptiveCompute.sv';shutil.copy2(ROOT/local.name,local)
    template=(BASE.parent/'run.tcl').read_text(encoding='utf-8-sig')
    template,count=re.subn(r'create_project \{[^}]+\}','create_project {'+(out/'capacity_soc.pds').as_posix()+'}',template,count=1)
    if count!=1 or template.count(BASE.as_posix())!=1:raise RuntimeError('baseline script structure changed')
    template=template.replace(BASE.as_posix(),local.as_posix())
    roms=[]
    for row in baseline['rom_inputs']:
        target=out/row['relative_path'];target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(row['path'],target)
        if sha(target)!=row['sha256']:raise RuntimeError('ROM identity mismatch')
        roms.append(dict(row,path=str(target)))
    script=out/'run.tcl';script.write_text(template)
    record={'status':'RUNNING_SYNTHESIS_ONLY','variant':'SERIAL_DRAINED_ACCUMULATOR_RETIREMENT','cpu_hz':125000000,'npu_hz':50000000,'enable_npu':1,
            'inputs':[{'kind':kind,'path':path,'sha256':sha(Path(path))} for kind,path in re.findall(r'(?m)^add_(design|constraint) \{([^}]+)\}',template)],
            'rom_inputs':roms,'resources_baseline':baseline['resources'],'full74_counts':counts,'full74_result_sha256':sha(ROOT/'full74_r2/RESULT.json'),
            'full74_directory':str(ROOT/'full74_r2'),'boot_image_bound':True,
            'module_result_sha256':sha(ROOT/'module_synth/RESULT.json'),'script_sha256':sha(script),'route_allowed':False,
            'stop_rule':'One synthesis; reject added DRM/APM, lost FF saving, invalid INIT or >3% LUT growth. No automatic Place/Route.'}
    write(out/'RESULT.json',record)
    start=time.monotonic()
    with (out/'pds.log').open('wb') as stream:
        process=subprocess.Popen([str(PDS),'-file',str(script)],cwd=out,stdout=stream,stderr=subprocess.STDOUT)
        record['pid']=process.pid;write(out/'RESULT.json',record)
        code=process.wait(timeout=1800)
    text=(out/'pds.log').read_text(errors='replace');resources={}
    for key,pattern in [('lut',r'Total LUTs:\s+(\d+)'),('lutram',r'LUTs as dram:\s+(\d+)'),('ff',r'Total Registers:\s+(\d+)'),('drm',r'Total DRMs =\s+([\d.]+)'),('apm',r'Total APMs =\s+([\d.]+)')]:
        values=re.findall(pattern,text)
        if values:resources[key]=float(values[-1])
    errors=re.findall(r'^.*Cannot open specified data file.*$',text,re.M)
    passed=code==0 and len(resources)==5 and 'Process "Synthesize" done.' in text and not errors and not re.search('Memory alloc failed|Program Error Out',text)
    record.update(status='PASS_SYNTHESIS_ONLY' if passed else 'FAIL_OR_INCOMPLETE',seconds=round(time.monotonic()-start,3),exit_code=code,resources=resources,initialization_errors=errors,pid=None,log_sha256=sha(out/'pds.log'))
    for extension in ['vm','adf','snr']:
        stem=TOP if extension=='snr' else TOP+'_syn';path=out/('prj_tasks/syn_1/synthesize/'+stem+'.'+extension)
        if path.exists():record[extension]={'path':str(path),'sha256':sha(path),'bytes':path.stat().st_size}
    if passed:
        from analyze_c10_interconnect import modules,cells
        primitive=cells(modules(Path(record['vm']['path']),['P125AdaptiveCompute'])['P125AdaptiveCompute'])
        record['mapped_shadow_ff']=sum(c['kind'].startswith('GTP_DFF') and bool(re.match(r'shadow_\d+_\d+',c['instance'])) for c in primitive)
        record['deltas']={k:resources[k]-baseline['resources'][k] for k in resources}
        record['mapping_gate']=record['mapped_shadow_ff']==0 and resources['drm']<=baseline['resources']['drm'] and resources['apm']==baseline['resources']['apm'] and resources['ff']<=baseline['resources']['ff']-25000 and resources['lut']<=baseline['resources']['lut']*1.03
    write(out/'RESULT.json',record);write(EVIDENCE/'SOC_SYNTHESIS.json',record)
    print(json.dumps({k:record.get(k) for k in ['status','seconds','resources','deltas','mapping_gate']}),flush=True)


def serial_full74_tb():
    source=REPO/'evidence/c10_freertos_sim_only_20261029_r13/tb_graph74_freertos.sv'
    if sha(source)!='7877d238d007652c968526d7e91300b852fbdb2d06bb8bb65483f4d552b7b857':raise RuntimeError('test source changed')
    text=source.read_text()
    old='if(low_writes[b]==0||high_writes[b]==0||reads[b]==0||holds[b]==0||checks[b]==0||overlap[b]==0)'
    new='if(low_writes[b]==0||high_writes[b]==0||reads[b]==0||holds[b]==0||checks[b]==0||(b==0&&overlap[b]==0)||(b==1&&overlap[b]!=0))'
    if text.count(old)!=1:raise RuntimeError('coverage anchor')
    text=text.replace(old,new)
    anchor=' integer heights[0:73]'
    if text.count(anchor)!=1:raise RuntimeError('serial assertion anchor')
    text=text.replace(anchor,''' // Serial scheduling removes only region1 simultaneous read/write coverage.
 // Keep every per-port/data/mask/phase assertion; prove the new ownership rule.
 always@(posedge clk)if(rst_n&&ep.engine.shared.compute.shadowValid&&
   (ep.engine.shared.compute.fire||ep.engine.shared.compute.io_cmdReady))
    $fatal(1,"serial retirement accepted new accumulator owner");
'''+anchor)
    out=ROOT/'serial_full74_test';out.mkdir(exist_ok=False)
    target=out/'tb_graph74_freertos.sv';target.write_text(text)
    (EVIDENCE/'serial_full74_test.patch').write_text(''.join(difflib.unified_diff(source.read_text().splitlines(True),text.splitlines(True),fromfile='frozen_full74',tofile='serial_full74')))
    write(out/'RESULT.json',{'status':'PREPARED','original_sha256':sha(source),'test_sha256':sha(target),
          'reason':'First run completed all74 numeric checks and exact post detections; failed only mandatory region1 overlap>0 coverage. Serial candidate requires overlap==0 instead; every semantic/data check retained plus live command/feed exclusion assertion.',
          'failed_run':str(ROOT/'full74/RESULT.json'),'failed_log_sha256':sha(ROOT/'full74/run.log')})


def archive_full74():
    full=read(ROOT/'full74_r2/RESULT.json')
    text=(ROOT/'full74_r2/run.log').read_text(errors='replace')
    baseline=read(REPO/'evidence/C10_DEPLOYMENT_20261029/GOLDEN_SIM_RESULT.json')
    final=re.search(r'^PASS P125_CPU74 (.+)$',text,re.M)
    counts={k:int(v) for k,v in re.findall(r'(\w+)=(\d+)',final[1])} if final else {}
    old={k:int(v) for k,v in re.findall(r'(\w+)=(\d+)',baseline['final_markers'][0])}
    ops=[int(v) for v in re.findall(r'CPU74_OP_PASS op=(\d+)',text)]
    passed=full['status']=='PASS' and ops==list(range(74)) and full['sha256']==sha(ROOT/'P125AdaptiveCompute.sv') and all(counts.get(k)==old[k] for k in ['ops','conv','detections','raw32','useful','peak','verified_bytes','full74_function'])
    cycle_ratio=counts.get('hardware_cycles',0)/old['hardware_cycles']
    if not passed or not 1<=cycle_ratio<=1.25:raise RuntimeError('Full74 data/throughput gate failed')
    result={'status':'PASS_FULL74_NUMERIC_GOLDEN_SERIAL_LIFETIME_CONTRACT','clock_scope':full['clock_qualification'],
            'counts':counts,'baseline_counts':old,'hardware_cycle_increase_percent':round((cycle_ratio-1)*100,4),
            'candidate_sha256':full['sha256'],'run_seconds':full['steps'][-1]['seconds'],'compile_seconds':full['steps'][0]['seconds'],
            'all74_op_checks':True,'testbench_sha256':full['overrides_sha256']['tb_graph74_freertos.sv'],
            'first_run':'FAILED_ONLY_MANDATORY_OVERLAP_COVERAGE; all74 numeric checks and exactpost succeeded before final coverage report',
            'coverage_change':'region0 overlap>0 retained; serial region1 must have zero overlap; every physical port/data/phase/mask/Fence assertion retained, plus command/feed exclusion while output live.',
            'ddr_scope':'Transaction totals are measured, not required to match fixed timing. Same golden data, same graph, no extra model reread requested by candidate.'}
    write(EVIDENCE/'FULL74_COMPARISON.json',result)
    for name in ['run.log','RESULT.json']:shutil.copy2(ROOT/'full74_r2'/name,EVIDENCE/('FULL74_'+name))
    write(ROOT/'FULL74_GATE.json',result)
    print(json.dumps({k:result[k] for k in ['status','run_seconds','hardware_cycle_increase_percent','counts']}),flush=True)


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('stage',choices=['prepare','simulate','synth','archive_synth','soc_synth','serial_full74_tb','archive_full74']);ap.add_argument('--label',default='directed');args=ap.parse_args()
    if not re.fullmatch('[a-z0-9_]+',args.label): raise ValueError('invalid label')
    if args.stage=='archive_synth': synth(archive_only=True)
    elif args.stage=='simulate': simulate(args.label)
    else: globals()[args.stage]()
