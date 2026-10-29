"""512B real SD weight transfer, CPU CRC, and actual C10 op0; other assets SIM_ONLY."""
import argparse
import difflib
import json
from pathlib import Path
import re
import shutil
import subprocess
import time
import zlib

from run_c10_boot_placement import REPO,read,sha,write
from run_c10_sd_cpu import wsl,windows

LAB=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments')
ROOT=LAB/'deployment_r1/sd_weight_operator'
BASE=LAB/'boot_read_ports_r1/full74'
EVIDENCE=REPO/'evidence/C10_DEPLOYMENT_20261029'


def prepare():
    ROOT.mkdir(exist_ok=False)
    with (LAB/'deployment_r1/sd_model_only/C10/MODEL.BIN').open('rb') as f:
        f.seek(0x04000000-0x02800000);payload=f.read(512)
    if len(payload)!=512 or not any(payload):raise RuntimeError('invalid op0 weight source')
    (ROOT/'weights.bin').write_bytes(payload)
    (ROOT/'weight_bytes.memh').write_text(''.join('%02x\n'%v for v in payload))
    (ROOT/'payload_config.h').write_text('#define PAYLOAD_LBA 0x123u\n#define PAYLOAD_CRC 0x%08xu\n'%zlib.crc32(payload))
    card=(LAB/'sd_cpu_payload_r1/sd_payload_card_model.sv').read_text()
    if card.count('feature_512_bytes.memh')!=1:raise RuntimeError('card source changed')
    (ROOT/'sd_card_model.sv').write_text(card.replace('feature_512_bytes.memh','weight_bytes.memh'))
    source=REPO/'evidence/c10_freertos_sim_only_20261029_r13/tb_graph74_freertos.sv'
    if sha(source)!='7877d238d007652c968526d7e91300b852fbdb2d06bb8bb65483f4d552b7b857':raise RuntimeError('source changed')
    original=source.read_text();text=original
    def replace(a,b):
        nonlocal text
        if text.count(a)!=1:raise RuntimeError('test anchor changed '+a[:50])
        text=text.replace(a,b)
    replace('.SD_DATA_CLK_HZ(50_000_000), .SD_IO_PIPELINE(1)', '.SD_DATA_CLK_HZ(6_250_000), .SD_IO_PIPELINE(0)')
    for a,b in [('.sdclk_o()', '.sdclk_o(sd_clk)'),('.sdcmd_io()', '.sdcmd_io(sd_cmd)'),('.sddat_io()', '.sddat_io(sd_dat)')]:replace(a,b)
    replace(".inject_write_error(1'b0)",'.inject_write_error(inject_bresp)')
    text=text.replace(' integer heights[0:73]',''' tri1 sd_cmd;tri1[3:0]sd_dat;wire sd_clk;
 bit inject_bresp,corrupt_readback;initial begin inject_bresp=$test$plusargs("inject_bresp");corrupt_readback=$test$plusargs("corrupt_readback");end
 defparam cpu.u_peripherals.u_axi2sd.INIT_PRECLOCKS=80;
 wire[31:0]card_commands,card_sectors;
 sd_card_read_model card(.clk(sd_clk),.rst_n(rst_n),.cmd(sd_cmd),.dat(sd_dat),.commands(card_commands),.sectors(card_sectors));
 reg[7:0]sd_expected[0:511];initial $readmemh("weight_bytes.memh",sd_expected);
 integer sd_starts=0,sd_done=0,cpu_readbacks=0,npu_starts=0;
 reg[31:0]sd_marker=0;bit corrupted=0;
 task automatic sd_finish(input string marker);
  $display("%s commands=%0d sectors=%0d SD_starts=%0d SD_done=%0d CPU_reads=%0d NPU_starts=%0d DDR_aw=%0d DDR_b=%0d raw0=%0d",marker,card_commands,card_sectors,sd_starts,sd_done,cpu_readbacks,npu_starts,ddr.aw_count,ddr.b_count,raw_counts[0]);
  $finish;
 endtask
 always@(posedge ui_clk)if(rst_n)begin
  if(cpu.u_peripherals.wr_complete&&!cpu.u_peripherals.wr_internal_done_r&&cpu.u_peripherals.wr_target_r==2&&cpu.u_peripherals.wr_addr_r==32'h10002000)
   sd_marker=cpu.u_peripherals.wr_wdata_r;
  if(dma_w2_write_start_o)begin
   sd_starts++;
   if(dma_w2_addr_base_o!==32'h14000000||dma_w2_filesize_o!=128)$fatal(1,"incorrect SD weight address");
  end
  if(dma_w2_done_i)begin
   sd_done++;
   if(ddr.b_count+int'(ddr.bvalid&&ddr.bready)!=ddr.aw_count)$fatal(1,"SD done before B");
   if(!inject_bresp)for(integer i=0;i<512;i++)if(ddr.mem['h04000000+i]!==sd_expected[i])$fatal(1,"weight SD/DDR byte mismatch %0d",i);
   if(corrupt_readback&&!corrupted)begin ddr.mem['h04000011]^=1;corrupted=1;end
  end
  if(dma_r2_read_start_o&&dma_r2_addr_base_o>=32'h14000000&&dma_r2_addr_base_o<32'h14000200)cpu_readbacks++;
  if(npu_wr_valid_o&&npu_wr_ready_i&&npu_wr_addr_o==8&&npu_wr_data_o==1)begin
   npu_starts++;
   if(sd_done!=1||cpu_readbacks!=512||inject_bresp||corrupt_readback)$fatal(1,"NPU started before legal SD payload CRC");
  end
  if(inject_bresp&&sd_marker==32'hbad00005)begin
   if(npu_starts||sd_done!=1||cpu_readbacks)$fatal(1,"vacuous SD BRESP failure");
   sd_finish("CPU_SD_WEIGHT_EXPECTED_BRESP_PASS");
  end else if(corrupt_readback&&sd_marker==32'hbad00006)begin
   if(npu_starts||!corrupted||cpu_readbacks!=512)$fatal(1,"vacuous SD CRC failure");
   sd_finish("CPU_SD_WEIGHT_EXPECTED_CRC_PASS");
  end else if(sd_marker[31:16]==16'hbad0)$fatal(1,"SD weight firmware failure %h",sd_marker);
  if(sd_marker==32'h600d5200)begin
   if(inject_bresp||corrupt_readback||sd_done!=1||sd_starts!=1||card_sectors!=1||cpu_readbacks!=512||npu_starts!=1||raw_counts[0]!=1638400||protocol_error)$fatal(1,"incomplete CPU/SD/C10 exercise");
   check_visible(0);
   sd_finish("CPU_SD_WEIGHT_ACTUAL_OP0_GOLDEN_PASS");
  end
 end
 integer heights[0:73]''')
    replace("#0.001;for(integer i=0;i<1638400;i++)ddr.mem['h07000000+i]=8'ha5;",
            "#0.001;for(integer i=0;i<512;i++)ddr.mem['h04000000+i]=8'h5a;\n  for(integer i=0;i<1638400;i++)ddr.mem['h07000000+i]=8'ha5;")
    # Stop only through the new CPU completion and negative markers. The
    # existing independent op0 raw/mask/quant/activation checks remain live.
    start=text.index("  wait(ep.report_o==32'h600dcafe)")
    end=text.index('  $finish;\n end',start)+len('  $finish;')
    text=text[:start]+'  wait(1\'b0);'+text[end:]
    target=ROOT/'tb_graph74_freertos.sv';target.write_text(text)
    (EVIDENCE/'sd_weight_testbench.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True),text.splitlines(True),fromfile='frozen_full74',tofile='sd_weight_op0')))
    lines=(BASE/'sources.f').read_text().splitlines()
    lines=[wsl(target) if p.endswith('/tb_graph74_freertos.sv') else p for p in lines]+[wsl(ROOT/'sd_card_model.sv')]
    (ROOT/'sources.f').write_text('\n'.join(lines)+'\n')
    for path in ['silu.mem','boot.memh','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem']:
        dest=ROOT/path;dest.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(BASE/path,dest)
    start_source=(REPO/'tests/c10_sd_cpu/start.S').read_text().replace('li sp,0xf000','li sp,0x84210000')
    (ROOT/'start.S').write_text(start_source)
    (ROOT/'link.ld').write_text('ENTRY(_start)\nSECTIONS { . = 0x84300000; .text : { *(.text.start) *(.text*) } .rodata : { *(.rodata*) } .data : { *(.data*) } .bss : { *(.bss*) *(COMMON) } ASSERT(. < 0x84340000,"application overflow") }\n')
    package=REPO/'evidence/c10_firmware_build_20261029_r16/source/software';fat=package/'fatfs_cn';sw=REPO/'designs/v0.6.0-d750-175-camera-touch-integration/software'
    sources=[ROOT/'start.S',REPO/'tests/c10_sd_cpu/npu_weight_main.c',sw/'c10_payload.c',fat/'drivers/sdio.c']
    flags=['-march=rv32im_zicsr','-mabi=ilp32','-mno-relax','-msmall-data-limit=0','-O2','-ffreestanding','-fno-builtin','-ffunction-sections','-fdata-sections','-nostdlib','-nostartfiles','-Wl,--gc-sections,--no-relax','-T',wsl(ROOT/'link.ld')]
    flags+=['-I'+wsl(p) for p in [sw,ROOT,package/'freertos_demo/app',fat/'include',fat/'drivers',fat/'fs/fatfs']]+['-I/usr/include/newlib']
    subprocess.run(['wsl.exe','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc']+flags+[wsl(p) for p in sources]+['-lgcc','-o',wsl(ROOT/'app.elf')],check=True,timeout=60)
    subprocess.run(['wsl.exe','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',wsl(ROOT/'app.elf'),wsl(ROOT/'app.bin')],check=True,timeout=15)
    (ROOT/'app.memh').write_text('@00300000\n'+''.join('%02x\n'%b for b in (ROOT/'app.bin').read_bytes()))
    record={'status':'PREPARED_NOT_EXECUTED','scope':'CPU_NATIVE_SD_512B_OP0_WEIGHTS_DDR_MODEL_ACTUAL_NPU; other model/camera/Bias SIM_ONLY; baremetal not FatFs/FreeRTOS fullpayload or BOARD',
            'payload_sha256':sha(ROOT/'weights.bin'),'payload_crc32':'%08x'%zlib.crc32(payload),'descriptor_offset':'0x04000000','cpu_alias':'0x94000000','ddr_local':'0x14000000',
            'payload_source':'MODEL.BIN byte offset0x01800000;432 op0 weights plus80 real padding bytes','source_model_sha256':sha(LAB/'deployment_r1/sd_model_only/C10/MODEL.BIN'),
            'firmware_sha256':sha(ROOT/'app.elf'),'app_sha256':sha(ROOT/'app.bin'),'software_inputs_sha256':{str(p):sha(p) for p in sources+[ROOT/'link.ld',ROOT/'payload_config.h']},
            'rtl_inputs_sha256':{str(windows(p)):sha(windows(p)) for p in lines if p.startswith('/mnt/')},'simulation_init_preclocks':80,'hardware_init_preclocks':64000}
    write(ROOT/'PREPARED.json',record)


def compile_sim():
    if (ROOT/'compile.log').exists():raise RuntimeError('no duplicate compile')
    prepared=read(ROOT/'PREPARED.json')
    for path,digest in prepared['rtl_inputs_sha256'].items():
        if sha(Path(path))!=digest:raise RuntimeError('prepared RTL changed: '+path)
    cmd=read(BASE/'RESULT.json')['steps'][0]['command'][:];cmd[cmd.index('--cd')+1]=wsl(ROOT)
    started=time.monotonic()
    with (ROOT/'compile.log').open('wb') as stream:code=subprocess.run(cmd,cwd=ROOT,stdout=stream,stderr=subprocess.STDOUT,timeout=330).returncode
    write(ROOT/'COMPILE.json',{'status':'PASS' if code==0 else 'FAIL','exit_code':code,'seconds':round(time.monotonic()-started,3),'command':cmd,'log_sha256':sha(ROOT/'compile.log'),
                              'prepared_sha256':sha(ROOT/'PREPARED.json'),'executable_sha256':sha(ROOT/'obj/sim') if code==0 else None})
    if code:raise RuntimeError('SD weight compile failed')


def bind_init_parameter():
    """Verilator 5.020 cannot elaborate the former multi-level defparam."""
    failed=read(ROOT/'COMPILE.json')
    if failed['status']!='FAIL':raise RuntimeError('only recover the recorded elaboration failure')
    history=ROOT/'compile_failure_r1';history.mkdir(exist_ok=False)
    for name in ['COMPILE.json','compile.log','PREPARED.json','tb_graph74_freertos.sv','sources.f']:
        shutil.copy2(ROOT/name,history/name)
    text=(ROOT/'tb_graph74_freertos.sv').read_text()
    anchor=' defparam cpu.u_peripherals.u_axi2sd.INIT_PRECLOCKS=80;\n'
    if text.count(anchor)!=1:raise RuntimeError('initialization override changed')
    target=ROOT/'tb_graph74_freertos.sv';target.write_text(text.replace(anchor,''))
    lines=(ROOT/'sources.f').read_text().splitlines()
    source=next(windows(p) for p in lines if p.endswith('/AXI2SD.v'))
    model=source.read_text();parameter='parameter integer INIT_PRECLOCKS = 64000,'
    if model.count(parameter)!=1:raise RuntimeError('production parameter declaration changed')
    local=ROOT/'AXI2SD_init80.v';local.write_text(model.replace(parameter,'parameter integer INIT_PRECLOCKS = 80,'))
    lines=[wsl(local) if p==wsl(source) else p for p in lines]
    (ROOT/'sources.f').write_text('\n'.join(lines)+'\n')
    prepared=read(ROOT/'PREPARED.json')
    prepared['rtl_inputs_sha256']={str(windows(p)):sha(windows(p)) for p in lines if p.startswith('/mnt/')}
    prepared['initialization_binding']={'source':str(source),'source_sha256':sha(source),'local_sha256':sha(local),
        'scope':'Only default INIT_PRECLOCKS64000->80 for simulation startup; actual SD pins/commands/data/CRC unchanged.',
        'first_failure':'compile_failure_r1/compile.log: Verilator5.020 does not support multi-level defparam'}
    write(ROOT/'PREPARED.json',prepared)
    original=(REPO/'evidence/c10_freertos_sim_only_20261029_r13/tb_graph74_freertos.sv').read_text()
    (EVIDENCE/'sd_weight_testbench.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True),target.read_text().splitlines(True),fromfile='frozen_full74',tofile='sd_weight_op0')))
    for name in ['COMPILE.json','compile.log']:(ROOT/name).unlink()


def bind_formal_byte_read():
    failed=read(ROOT/'nominal/RESULT.json')
    if failed['status']!='FAIL':raise RuntimeError('expected archived first CPU read failure')
    history=ROOT/'byte_read_failure_r1';history.mkdir(exist_ok=False)
    for name in ['COMPILE.json','compile.log','PREPARED.json','tb_graph74_freertos.sv','sources.f']:
        shutil.copy2(ROOT/name,history/name)
    baseline=read(LAB/'capture_fanout_r1/soc_synth_initialized/RESULT.json')
    lookup={Path(r['path']).name:r for r in baseline['inputs'] if r['kind']=='design'}
    lines=(ROOT/'sources.f').read_text().splitlines()
    changes=[]
    for name in ['soc_axi_addr_decoder.v','axi32_dma_axis_adapter.v']:
        old=next(p for p in lines if Path(p).name==name);row=lookup[name];source=Path(row['path'])
        if sha(source)!=row['sha256']:raise RuntimeError('protected formal input changed')
        changes.append({'name':name,'old':old,'old_sha256':sha(windows(old)),'formal':str(source),'formal_sha256':sha(source)})
        lines=[wsl(source) if p==old else p for p in lines]
    (ROOT/'sources.f').write_text('\n'.join(lines)+'\n')
    target=ROOT/'tb_graph74_freertos.sv';text=target.read_text()
    text=text.replace(' integer sd_starts=0,sd_done=0,cpu_readbacks=0,npu_starts=0;',
        ' integer sd_starts=0,sd_done=0,cpu_readbacks=0,npu_starts=0,weight_axi_reads=0;\n reg[31:0]previous_sd_marker=0;')
    anchor=' always@(posedge ui_clk)if(rst_n)begin\n  if(cpu.u_peripherals.wr_complete'
    if text.count(anchor)!=1:raise RuntimeError('probe anchor changed')
    text=text.replace(anchor,''' always@(posedge ui_clk)if(rst_n)begin
  if(sd_marker!=previous_sd_marker)begin $display("CPU_SD_WEIGHT_STAGE marker=%h SD_done=%0d CPU_reads=%0d NPU_starts=%0d",sd_marker,sd_done,cpu_readbacks,npu_starts);previous_sd_marker=sd_marker;end
  if(cpu.c_d_arvalid&&cpu.c_d_arready&&cpu.c_d_araddr[31:20]==12'h940&&cpu_readbacks<4)
   $display("CPU_WEIGHT_AR addr=%h size=%0d len=%0d",cpu.c_d_araddr,cpu.c_d_arsize,cpu.c_d_arlen);
  if(npu_starts&&ddr.arvalid&&ddr.arready&&ddr.araddr>=30'h14000000&&ddr.araddr<30'h14000200)weight_axi_reads++;
  if(cpu.u_peripherals.wr_complete''')
    text=text.replace('||raw_counts[0]!=1638400||protocol_error)', '||raw_counts[0]!=1638400||weight_axi_reads==0||protocol_error)')
    text=text.replace('   check_visible(0);', '   $display("CPU_SD_LOADED_WEIGHT_NPU_AXI_READS count=%0d",weight_axi_reads);\n   check_visible(0);')
    target.write_text(text)
    prepared=read(ROOT/'PREPARED.json')
    prepared['formal_byte_read_bindings']=changes
    prepared['first_execution_failure']={'result':str(ROOT/'nominal/RESULT.json'),'result_sha256':sha(ROOT/'nominal/RESULT.json'),
        'reason':'CPU LBU94000000 correctly trapped: stale simulation decoder/adapter only admit word accesses. Bind exactly the already-synthesized production byte-read implementations; no production RTL edit.'}
    prepared['rtl_inputs_sha256']={str(windows(p)):sha(windows(p)) for p in lines if p.startswith('/mnt/')}
    write(ROOT/'PREPARED.json',prepared)
    original=(REPO/'evidence/c10_freertos_sim_only_20261029_r13/tb_graph74_freertos.sv').read_text()
    (EVIDENCE/'sd_weight_testbench.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True),text.splitlines(True),fromfile='frozen_full74',tofile='sd_weight_op0')))
    for name in ['COMPILE.json','compile.log']:(ROOT/name).unlink()


def run_case(case):
    compiled=read(ROOT/'COMPILE.json');prepared=read(ROOT/'PREPARED.json')
    if (compiled['status']!='PASS' or compiled['prepared_sha256']!=sha(ROOT/'PREPARED.json')
            or compiled['executable_sha256']!=sha(ROOT/'obj/sim') or prepared['app_sha256']!=sha(ROOT/'app.bin')):
        raise RuntimeError('compiled/firmware input identity changed')
    out=ROOT/(case+'_r2' if 'formal_byte_read_bindings' in prepared else case);out.mkdir(exist_ok=False)
    cmd=read(BASE/'RESULT.json')['steps'][-1]['command'][:];cmd[cmd.index('--cd')+1]=wsl(ROOT)
    cmd=[('+APP_PRIVATE_MEMH='+wsl(ROOT/'app.memh')) if p.startswith('+APP_PRIVATE_MEMH=') else p for p in cmd]
    markers={'nominal':'CPU_SD_WEIGHT_ACTUAL_OP0_GOLDEN_PASS','bresp':'CPU_SD_WEIGHT_EXPECTED_BRESP_PASS','corrupt':'CPU_SD_WEIGHT_EXPECTED_CRC_PASS'}
    if case=='bresp':cmd+=['+inject_bresp']
    if case=='corrupt':cmd+=['+corrupt_readback']
    start=time.monotonic()
    timed_out=False
    with (out/'run.log').open('wb') as stream:
        try:code=subprocess.run(cmd,cwd=ROOT,stdout=stream,stderr=subprocess.STDOUT,timeout=930).returncode
        except subprocess.TimeoutExpired:code=None;timed_out=True
    text=(out/'run.log').read_text(errors='replace');passed=code==0 and markers[case] in text and not re.search(r'%Error|Assertion failed',text)
    result={'status':'PASS' if passed else 'FAIL_TIMEOUT' if timed_out else 'FAIL','case':case,'seconds':round(time.monotonic()-start,3),'exit_code':code,'command':cmd,
            'prepared_sha256':sha(ROOT/'PREPARED.json'),'executable_sha256':sha(ROOT/'obj/sim'),'log_sha256':sha(out/'run.log'),
            'markers':[l for l in text.splitlines() if markers[case] in l],
            'scope':read(ROOT/'PREPARED.json')['scope']}
    write(out/'RESULT.json',result);write(EVIDENCE/('SD_WEIGHT_'+case.upper()+'.json'),result)
    print(json.dumps(result),flush=True)
    if not passed:raise RuntimeError('SD weight operator failed')


def archive():
    prepared=read(ROOT/'PREPARED.json');compiled=read(ROOT/'COMPILE.json')
    for path,digest in prepared['rtl_inputs_sha256'].items():
        if sha(Path(path))!=digest:raise RuntimeError('runtime source changed: '+path)
    cases={}
    for case in ['nominal','bresp','corrupt']:
        folder=ROOT/(case+'_r2' if 'formal_byte_read_bindings' in prepared else case)
        path=folder/'RESULT.json'
        if not path.exists():cases[case]={'status':'PENDING'};continue
        result=read(path)
        if (result['prepared_sha256']!=sha(ROOT/'PREPARED.json') or
                result['executable_sha256']!=compiled['executable_sha256'] or
                result['log_sha256']!=sha(folder/'run.log')):raise RuntimeError('case identity changed')
        cases[case]={k:result[k] for k in ['status','seconds','exit_code','markers','log_sha256']}
        shutil.copy2(folder/'run.log',EVIDENCE/('SD_WEIGHT_'+case.upper()+'.log'))
    files=[p for p in ROOT.iterdir() if p.is_file() and p.name!='compile.log']+[ROOT/'obj/sim']
    for name in ['nominal','nominal_r2','bresp_r2','corrupt_r2','compile_failure_r1','byte_read_failure_r1']:
        folder=ROOT/name
        if folder.exists():files.extend(p for p in folder.iterdir() if p.is_file())
    all_pass=all(v['status']=='PASS' for v in cases.values())
    failed=any(v['status'].startswith('FAIL') for v in cases.values())
    result={'status':'PASS_CPU_SD_WEIGHT_OP0_WITH_TWO_NEGATIVES' if all_pass
            else 'FAIL_RECORDED_CASE' if failed
            else 'NOMINAL_PASS_NEGATIVES_PENDING' if cases['nominal']['status']=='PASS' else 'INCOMPLETE',
        'scope':prepared['scope'],'cases':cases,'prepared_sha256':sha(ROOT/'PREPARED.json'),
        'payload_sha256':prepared['payload_sha256'],'payload_crc32':prepared['payload_crc32'],
        'descriptor_offset':prepared['descriptor_offset'],'cpu_alias':prepared['cpu_alias'],'ddr_local':prepared['ddr_local'],
        'clocks':'SIM_ONLY_CPU_UI170_NPU100; not CPU125_NPU50 physical timing qualification',
        'other_assets':'Camera, Bias and remaining weights explicitly SIM_ONLY preloaded; the 512B SD target is poisoned before CPU starts.',
        'first_failure':prepared.get('first_execution_failure'),'formal_bindings':prepared.get('formal_byte_read_bindings'),
        'verilator_version':read(BASE/'RESULT.json')['verilator_version'],
        'artifacts':[{'path':str(p),'sha256':sha(p),'bytes':p.stat().st_size} for p in sorted(set(files))],
        'reproduce':'Exact command arrays are recorded in COMPILE.json and nominal_r2/bresp_r2/corrupt_r2 RESULT.json. PREPARED.json binds the final formal byte-read sources and simulation-only initialization override. Earlier failed bindings remain separate; do not replay known failures. Existing experiment is immutable; stage scripts refuse repeats.'}
    write(EVIDENCE/'SD_WEIGHT_SUITE.json',result)
    for name in ['PREPARED.json','COMPILE.json']:
        shutil.copy2(ROOT/name,EVIDENCE/('SD_WEIGHT_'+name))
    print(json.dumps({'status':result['status'],'cases':cases}),flush=True)


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('stage',choices=['prepare','bind_init_parameter','bind_formal_byte_read','compile','nominal','bresp','corrupt','archive']);args=ap.parse_args()
    if args.stage=='prepare':prepare()
    elif args.stage=='bind_init_parameter':bind_init_parameter()
    elif args.stage=='bind_formal_byte_read':bind_formal_byte_read()
    elif args.stage=='compile':compile_sim()
    elif args.stage=='archive':archive()
    else:run_case(args.stage)
