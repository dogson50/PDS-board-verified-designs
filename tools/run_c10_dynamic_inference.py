"""CPU inference-mode tests with two actual rawcamera inputs; never replaces Golden."""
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

ROOT=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/deployment_r1/dynamic')
BASE=ROOT.parent.parent/'boot_read_ports_r1/full74'
SOURCE=REPO/'evidence/c10_freertos_sim_only_20261029_r13/tb_graph74_freertos.sv'
EVIDENCE=REPO/'evidence/C10_DEPLOYMENT_20261029'


def prepare():
    # All unchanged assertions remain present. Only fixed-input numeric
    # oracle comparisons are conditional for the second, zero-camera input.
    if sha(SOURCE)!='7877d238d007652c968526d7e91300b852fbdb2d06bb8bb65483f4d552b7b857':
        raise RuntimeError('frozen testbench changed')
    if ROOT.exists():
        if (ROOT/'compile.log').exists():raise RuntimeError('compiled experiment is immutable')
        old=ROOT/'preparation_r1';old.mkdir(exist_ok=False)
        for name in ['tb_graph74_freertos.sv','PREPARED.json']:
            shutil.copy2(ROOT/name,old/name)
    ROOT.mkdir(exist_ok=True)
    original=SOURCE.read_text()
    text=original
    def replace(a,b):
        nonlocal text
        if text.count(a)!=1: raise RuntimeError('testbench anchor changed: '+a[:100])
        text=text.replace(a,b)
    marker=' integer heights[0:73]'
    if text.count(marker)!=1: raise RuntimeError('declaration anchor')
    text=text.replace(marker,' bit inference_zero; initial inference_zero=$test$plusargs("ZERO_CAMERA");\n'+marker)
    replace('seen_raw[index]||r[(t*8+l)*32+:32]!==raw_value(index)||q[(t*8+l)*8+:8]!==expected_q||a[(t*8+l)*8+:8]!==gold_act[gold_offsets[op]+off])',
            'seen_raw[index]||(!inference_zero && (r[(t*8+l)*32+:32]!==raw_value(index)||q[(t*8+l)*8+:8]!==expected_q||a[(t*8+l)*8+:8]!==gold_act[gold_offsets[op]+off])))')
    replace('if(ddr.mem[destinations[op]+i]!==gold_act[gold_offsets[op]+i])',
            'if(!inference_zero && ddr.mem[destinations[op]+i]!==gold_act[gold_offsets[op]+i])')
    replace('if(kinds[op]==1&&activations[op]&&','if(!inference_zero&&kinds[op]==1&&activations[op]&&')
    replace('if(op==1)begin\n    for(integer p=0;p<409600;p++)begin',
            'if(op==1&&!inference_zero)begin\n    for(integer p=0;p<409600;p++)begin')
    replace("wait(ep.report_o==32'h600dcafe)","wait(ep.report_o==32'h600d1fce)")
    post='if(!ep.post_done||ep.post.position_count_r!=8400||ep.post.total_candidates_r!=28||ep.post.nms_kept_r!=4||ep.post.nms_pairs_r!=41||ep.post.nms_signature_r!=1797171503||ep.post.checksum_r!=579111)'
    replace(post,'if(!ep.post_done||ep.post.position_count_r!=8400||ep.post.nms_kept_r>64||(!inference_zero&&(ep.post.total_candidates_r!=28||ep.post.nms_kept_r!=4||ep.post.nms_pairs_r!=41||ep.post.nms_signature_r!=1797171503||ep.post.checksum_r!=579111)))')
    for i in range(4):
        token='if(ep.post.det_record(%d)!=='%i
        if text.count(token)!=1: raise RuntimeError('post record anchor')
        text=text.replace(token,'if(!inference_zero&&ep.post.det_record(%d)!=='%i)
    replace("#0.001;for(integer i=0;i<1638400;i++)ddr.mem['h07000000+i]=8'ha5;",
            "#0.001;if(inference_zero)begin for(integer i=0;i<2764800;i++)ddr.mem['h02800000+i]=0; $display(\"SIM_ONLY_ZERO_CAMERA bytes=2764800 address=02800000\");end\n  for(integer i=0;i<1638400;i++)ddr.mem['h07000000+i]=8'ha5;")
    start=text.index('  $display("PASS P125_CPU74 stress=')
    end=text.index('\n',start)
    text=text[:start]+'''  if(result_reads!=ep.post.nms_kept_r*6 || count_reads!=1 || read_pending)
    $fatal(1,"CPU did not consume real post records reads=%0d count=%0d kept=%0d",result_reads,count_reads,ep.post.nms_kept_r);
  begin integer f;
    f=$fopen("metrics.json","w");
    $fwrite(f,"{\\"input_zero\\":%0d,\\"ops\\":%0d,\\"raw_values\\":%0d,\\"hardware_cycles\\":%0d,\\"ddr_aw\\":%0d,\\"ddr_b\\":%0d,\\"ddr_ar\\":%0d,\\"candidates\\":%0d,\\"detections\\":%0d,\\"checksum\\":%0d,\\"nms_signature\\":%0d,\\"cpu_result_reads\\":%0d,\\"independent_numeric_golden\\":%0d}\\n",
      inference_zero,cpu_reports,total_raw,ep.phase3_o,ddr.aw_count,ddr.b_count,ddr.ar_count,ep.post.total_candidates_r,ep.post.nms_kept_r,ep.post.checksum_r,ep.post.nms_signature_r,result_reads,!inference_zero);
    $fclose(f);
  end
  $display("PASS C10_CPU_DYNAMIC input_zero=%0d ops=%0d conv=63 raw=%0d products=%0d detections=%0d checksum=%0d numeric_golden=%0d SIM_ONLY=1",inference_zero,cpu_reports,total_raw,useful_products,ep.post.nms_kept_r,ep.post.checksum_r,!inference_zero);'''+text[end:]
    monitor='''
 // Observe real CPU transactions. Nothing in this monitor drives MMIO or DDR.
 reg read_pending=0; reg[11:0]result_addr; reg[31:0]selected_result=0;
 integer result_reads=0,count_reads=0;
 reg[183:0]physical_record; reg[31:0]expected_word;
 always@(posedge ui_clk)if(rst_n)begin
  if(npu_wr_valid_o&&npu_wr_ready_i&&npu_wr_addr_o==12'h650)selected_result=npu_wr_data_o;
  if(npu_rd_rsp_valid_i&&npu_rd_rsp_ready_o)begin
   if(!read_pending)$fatal(1,"unowned CPU MMIO read response");
   if(result_addr==12'h680)begin
    count_reads++;
    if(npu_rd_data_i!==ep.post.nms_kept_r)$fatal(1,"CPU count differs from hardware");
   end
   if(result_addr>=12'h684&&result_addr<=12'h698)begin
    physical_record=ep.post.det_record(selected_result);
    case(result_addr)
     12'h684:expected_word=physical_record[31:0];
     12'h688:expected_word=physical_record[63:32];
     12'h68c:expected_word=physical_record[95:64];
     12'h690:expected_word=physical_record[127:96];
     12'h694:expected_word={8'd0,physical_record[151:128]};
     12'h698:expected_word=physical_record[183:152];
     default:$fatal(1,"invalid result address");
    endcase
    if(npu_rd_data_i!==expected_word)$fatal(1,"CPU received altered detection");
    result_reads++;
    $display("CPU_ACTUAL_DETECTION record=%0d address=%h data=%h",selected_result,result_addr,npu_rd_data_i);
   end
   read_pending=0;
  end
  if(npu_rd_valid_o&&npu_rd_ready_i)begin
   if(read_pending)$fatal(1,"multiple CPU reads outstanding");
   read_pending=1;result_addr=npu_rd_addr_o;
  end
 end
'''
    text=text.replace('endmodule',monitor+'\nendmodule',1)
    target=ROOT/'tb_graph74_freertos.sv';target.write_text(text)
    (EVIDENCE/'dynamic_testbench.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True),text.splitlines(True),fromfile='frozen_golden_tb',tofile='dynamic_input_tb')))
    base=read(BASE/'RESULT.json');lines=(BASE/'sources.f').read_text().splitlines()
    for p,digest in base['resolved_rtl_inputs_sha256'].items():
        if sha(windows(p))!=digest:raise RuntimeError('compiled source changed: '+p)
    lines=[wsl(target) if p.endswith('/tb_graph74_freertos.sv') else p for p in lines]
    (ROOT/'sources.f').write_text('\n'.join(lines)+'\n')
    for path in ['silu.mem','boot.memh','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem']:
        dest=ROOT/path;dest.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(BASE/path,dest)
    write(ROOT/'PREPARED.json',{'status':'PREPARED','original_tb_sha256':sha(SOURCE),'new_tb_sha256':sha(target),
           'scope':'Original input keeps all numeric Golden; zero input keeps masks, coverage, all protocol/lifecycle/fence/arithmetic transform checks but has no independent full-model numeric oracle.',
           'inputs_sha256':{str(windows(p)):sha(windows(p)) for p in lines if p.startswith('/mnt/')}})


def compile_sim():
    if (ROOT/'compile.log').exists():raise RuntimeError('no repeat compile')
    for path,digest in read(ROOT/'PREPARED.json')['inputs_sha256'].items():
        if sha(Path(path))!=digest:raise RuntimeError('prepared RTL changed: '+path)
    source=read(BASE/'RESULT.json')['steps'][0]['command'][:]
    source[source.index('--cd')+1]=wsl(ROOT)
    start=time.monotonic()
    timed_out=False
    with (ROOT/'compile.log').open('wb') as stream:
        try:code=subprocess.run(source,cwd=ROOT,stdout=stream,stderr=subprocess.STDOUT,timeout=330).returncode
        except subprocess.TimeoutExpired:code=None;timed_out=True
    write(ROOT/'COMPILE.json',{'status':'PASS' if code==0 else 'FAIL_TIMEOUT' if timed_out else 'FAIL','exit_code':code,'seconds':round(time.monotonic()-start,3),'command':source,'log_sha256':sha(ROOT/'compile.log'),'prepared_sha256':sha(ROOT/'PREPARED.json'),'sim_sha256':sha(ROOT/'obj/sim') if code==0 else None})
    if code!=0:raise RuntimeError('dynamic compile failed')


def run_case(zero):
    compiled=read(ROOT/'COMPILE.json')
    if (compiled['status']!='PASS' or sha(ROOT/'obj/sim')!=compiled['sim_sha256']
            or compiled['prepared_sha256']!=sha(ROOT/'PREPARED.json')):raise RuntimeError('compile identity')
    for path,digest in read(ROOT/'PREPARED.json')['inputs_sha256'].items():
        if sha(Path(path))!=digest:raise RuntimeError('compiled input changed: '+path)
    firmware=ROOT.parent/'firmware_inference'
    manifest=read(firmware/'C10_FIRMWARE_BUILD_RESULT.json')
    app=firmware/'freertos_demo.app.bin'
    if manifest['run_mode']!='INFERENCE_RUN' or not manifest['sim_only_preloaded'] or sha(app)!=manifest['app_bin']['sha256']:raise RuntimeError('firmware identity')
    out=ROOT/('zero' if zero else 'original');out.mkdir(exist_ok=False)
    memh=out/'app.private.memh';memh.write_text('@00300000\n'+''.join('%02x\n'%b for b in app.read_bytes()))
    cmd=read(BASE/'RESULT.json')['steps'][-1]['command'][:]
    cmd[cmd.index('--cd')+1]=wsl(ROOT)
    cmd=[('+APP_PRIVATE_MEMH='+wsl(memh)) if p.startswith('+APP_PRIVATE_MEMH=') else p for p in cmd]
    if zero:cmd.append('+ZERO_CAMERA')
    payloads=[]
    for token in cmd:
        if token.startswith('+') and '=' in token:
            key,value=token[1:].split('=',1)
            if key=='DATA':payloads.extend(windows(value)/name for name in ['rgb.mem','feature.mem'])
            elif key in ['BOOT','MODEL','RAW','QUANT','REFERENCE']:payloads.append(windows(value))
    payloads.extend(ROOT/path for path in ['silu.mem','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem'])
    payload_hashes={str(path):sha(path) for path in payloads}
    metrics=ROOT/'metrics.json'
    if metrics.exists(): raise RuntimeError('unarchived metrics')
    start=time.monotonic()
    timed_out=False
    with (out/'run.log').open('wb') as stream:
        try:code=subprocess.run(cmd,cwd=ROOT,stdout=stream,stderr=subprocess.STDOUT,timeout=930).returncode
        except subprocess.TimeoutExpired:code=None;timed_out=True
    text=(out/'run.log').read_text(errors='replace')
    ops=[int(v) for v in re.findall(r'CPU74_OP_PASS op=(\d+)',text)]
    passed=code==0 and ops==list(range(74)) and 'PASS C10_CPU_DYNAMIC' in text and not re.search(r'%Error|Assertion failed',text) and metrics.exists()
    result={'status':'PASS_CPU_ACTUAL_INPUT_RESPONSE_SIM_ONLY' if passed else 'FAIL_TIMEOUT' if timed_out else 'FAIL','input_zero':zero,'seconds':round(time.monotonic()-start,3),'exit_code':code,
            'command':cmd,'firmware_manifest_sha256':sha(firmware/'C10_FIRMWARE_BUILD_RESULT.json'),'firmware_app_sha256':sha(app),
            'rtl_manifest_sha256':sha(ROOT/'PREPARED.json'),'sim_sha256':sha(ROOT/'obj/sim'),'log_sha256':sha(out/'run.log'),'ops':ops,
            'runtime_inputs_sha256':payload_hashes,'rawcamera_override':'2,764,800 zero bytes at DDR model offset0x02800000' if zero else 'Unmodified model DDR preload',
            'scope':'SIM_ONLY_PRELOAD_CPU_INSTRUCTIONS_SHARED_DMA_DDR_NOT_SD_TRANSFER_NOT_BOARD; zero input is not independently numerically certified'}
    if metrics.exists():shutil.move(str(metrics),str(out/'metrics.json'));result['metrics']=read(out/'metrics.json')
    write(out/'RESULT.json',result);write(EVIDENCE/('DYNAMIC_ZERO.json' if zero else 'DYNAMIC_ORIGINAL.json'),result)
    print(json.dumps({k:result[k] for k in ['status','seconds','exit_code','input_zero']}),flush=True)
    if not passed:raise RuntimeError('dynamic execution failed')


def archive():
    compiled=read(ROOT/'COMPILE.json');prepared=read(ROOT/'PREPARED.json')
    cases={};records={};artifacts=[]
    for name in ['original','zero']:
        folder=ROOT/name;result=read(folder/'RESULT.json')
        if (result['status']!='PASS_CPU_ACTUAL_INPUT_RESPONSE_SIM_ONLY'
                or result['rtl_manifest_sha256']!=sha(ROOT/'PREPARED.json')
                or result['sim_sha256']!=compiled['sim_sha256']
                or result['log_sha256']!=sha(folder/'run.log')
                or result['metrics']!=read(folder/'metrics.json')):
            raise RuntimeError('dynamic case is not qualified: '+name)
        text=(folder/'run.log').read_text(errors='replace')
        records[name]=re.findall(r'CPU_ACTUAL_DETECTION record=(\d+) address=([0-9a-f]+) data=([0-9a-f]+)',text)
        cases[name]=result
        for path in folder.iterdir():
            if path.is_file():artifacts.append({'path':str(path),'bytes':path.stat().st_size,'sha256':sha(path)})
        shutil.copy2(folder/'run.log',EVIDENCE/('DYNAMIC_'+name.upper()+'.log'))
    if (cases['original']['firmware_app_sha256']!=cases['zero']['firmware_app_sha256']
            or cases['original']['runtime_inputs_sha256']!=cases['zero']['runtime_inputs_sha256']
            or cases['original']['metrics']['independent_numeric_golden']!=1
            or cases['zero']['metrics']['independent_numeric_golden']!=0
            or cases['original']['metrics']['input_zero']!=0
            or cases['zero']['metrics']['input_zero']!=1):
        raise RuntimeError('two-input contract changed')
    for path,digest in cases['original']['runtime_inputs_sha256'].items():
        if sha(Path(path))!=digest:raise RuntimeError('runtime payload changed: '+path)
    changed=records['original']!=records['zero']
    result={'status':'PASS_TWO_INPUT_CPU_RESPONSE_SIM_ONLY' if changed else 'FAIL_OUTPUTS_DID_NOT_CHANGE',
        'scope':'Actual CPU/FreeRTOS instruction execution, C10 computation, shared DMA/DDR and hardware post-result reads; SIM_ONLY preloaded model, not SD/FatFs or BOARD.',
        'numeric_qualification':{'original':'Full independent numeric Golden','zero':'Input response and protocol coverage only; no independent numeric oracle'},
        'cases':cases,'actual_cpu_detection_words':records,'detection_outputs_changed':changed,
        'prepared_sha256':sha(ROOT/'PREPARED.json'),'executable_sha256':sha(ROOT/'obj/sim'),
        'tool_version':read(BASE/'RESULT.json')['verilator_version'],'artifacts':artifacts,
        'reproduce':'Recorded command arrays in COMPILE.json and original/zero RESULT.json; immutable experiment refuses accidental repeats.'}
    write(EVIDENCE/'DYNAMIC_SUITE.json',result)
    for name in ['PREPARED.json','COMPILE.json']:shutil.copy2(ROOT/name,EVIDENCE/('DYNAMIC_'+name))
    print(json.dumps({'status':result['status'],'detection_outputs_changed':changed}),flush=True)
    if not changed:raise RuntimeError('no dynamic detection response')


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('stage',choices=['prepare','compile','original','zero','archive']);args=ap.parse_args()
    if args.stage=='prepare':prepare()
    elif args.stage=='compile':compile_sim()
    elif args.stage=='archive':archive()
    else:run_case(args.stage=='zero')
