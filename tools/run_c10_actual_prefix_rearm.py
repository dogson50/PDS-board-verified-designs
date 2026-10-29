"""Real CPU and unmodified endpoint, two prefix generations, persistent DDR."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import time
import zlib

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl, windows

EXP = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments')
BASE = EXP/'boot_read_ports_r1/full74'
OUT = EXP/'deployment_r1/actual_prefix_rearm_r1'
EVIDENCE = REPO/'evidence/C10_ACTUAL_PREFIX_REARM_20261030'
SW = REPO/'designs/v0.6.0-d750-175-camera-touch-integration/software'
FAT = REPO/'evidence/c10_firmware_build_20261029_r16/source/software/fatfs_cn'


def step(name, command, budget):
    log = OUT/(name+'.log')
    if log.exists():raise RuntimeError('immutable experiment step: '+name)
    start = time.monotonic()
    with log.open('wb') as stream:
        try:code = subprocess.run(command, cwd=OUT, stdout=stream, stderr=subprocess.STDOUT, timeout=budget).returncode
        except subprocess.TimeoutExpired:code = None
    result = dict(status='PASS_PROCESS_ONLY' if code == 0 else 'FAIL', exit_code=code,
                  seconds=round(time.monotonic()-start, 3), command=command, log_sha256=sha(log))
    write(OUT/(name+'.json'), result)
    shutil.copy2(log, EVIDENCE/log.name)
    if code != 0:raise RuntimeError('failed '+name)
    return result


def prepare():
    baseline = read(BASE/'RESULT.json')
    for path, digest in baseline['resolved_rtl_inputs_sha256'].items():
        if sha(windows(path)) != digest:raise RuntimeError('frozen source changed '+path)
    if OUT.exists() and any(OUT.iterdir()):raise RuntimeError('prepared directory is immutable')
    OUT.mkdir(exist_ok=True);EVIDENCE.mkdir(exist_ok=True)
    source_lines=(BASE/'sources.f').read_text().splitlines()
    source_tb=next(windows(p) for p in source_lines if p.endswith('/tb_graph74_freertos.sv'))
    original = source_tb.read_text()
    begin = original.index(' reg clk=0;always #5')
    end = original.index(' // Observation only.', begin)
    body = original[begin:end]
    body = body.replace('always #5 clk=~clk', 'always #10 clk=~clk').replace('always #2.941176 ui_clk=~ui_clk', 'always #4 ui_clk=~ui_clk')
    body = body.replace('.UART_CLOCK_HZ(170_000_000), .SD_CLOCK_HZ(170_000_000)', '.UART_CLOCK_HZ(125_000_000), .SD_CLOCK_HZ(125_000_000)')
    body = body.replace('.clk(ui_clk),.rst_n(rst_n),.npu_clk(clk),.npu_rst_n(rst_n)', '.clk(ui_clk),.rst_n(endpoint_ui_rst_n),.npu_clk(clk),.npu_rst_n(endpoint_npu_rst_n)')
    # Admission blocks only new transactions; accepted responses must drain.
    body = body.replace('.wr_valid_i(npu_wr_valid_o),.wr_ready_o(npu_wr_ready_i)', '.wr_valid_i(npu_wr_valid_o&&!block_new),.wr_ready_o(ep_wr_ready)')
    body = body.replace('.rd_valid_i(npu_rd_valid_o),.rd_ready_o(npu_rd_ready_i)', '.rd_valid_i(npu_rd_valid_o&&!block_new),.rd_ready_o(ep_rd_ready)')
    body += ' wire ep_wr_ready,ep_rd_ready;\n assign npu_wr_ready_i=ep_wr_ready&&!block_new;\n assign npu_rd_ready_i=ep_rd_ready&&!block_new;\n'
    tb = OUT/'tb_graph74.sv'
    tb.write_text('`timescale 1ns/1ps\n`include "soc_address_map.vh"\nmodule tb_graph74 #(parameter DDR_STRESS=0);\n'+body+(REPO/'tests/tb_c10_rearm_prefix_tail.sv').read_text())
    lines = (BASE/'sources.f').read_text().splitlines()
    lines = [wsl(tb) if p.endswith('/tb_graph74_freertos.sv') else p for p in lines]
    lines.append(wsl(REPO/'tests/rtl/c10_frame_rearm.sv'))
    (OUT/'sources.f').write_text('\n'.join(lines)+'\n')
    for name in ['silu.mem','boot.memh','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem']:
        target=OUT/name;target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(BASE/name,target)
    start=(REPO/'tests/c10_sd_cpu/start.S').read_text().replace('li sp,0xf000','li sp,0x84210000')
    (OUT/'start.S').write_text(start)
    (OUT/'link.ld').write_text('ENTRY(_start)\nSECTIONS { . = 0x84300000; .text : { *(.text.start) *(.text*) } .rodata : { *(.rodata*) } .data : { *(.data*) } .bss : { *(.bss*) *(COMMON) } ASSERT(. < 0x84340000,"application overflow") }\n')
    runtime = baseline['steps'][-1]['command'][:]
    values = dict(p[1:].split('=',1) for p in runtime if p.startswith('+') and '=' in p)
    with windows(values['REFERENCE']).open('rb') as stream:
        stream.seek(6553600);output_crc=zlib.crc32(stream.read(64))
    model=EXP/'deployment_r1/sd_model_only/C10/MODEL.BIN'
    with model.open('rb') as stream:stream.seek(0x01800000);weight_crc=zlib.crc32(stream.read(512))
    (OUT/'rearm_config.h').write_text('#define REARM_WEIGHT_CRC 0x%08xu\n#define REARM_OUTPUT_CRC 0x%08xu\n'%(weight_crc,output_crc))
    build=['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc','-march=rv32im_zicsr','-mabi=ilp32',
           '-mno-relax','-msmall-data-limit=0','-O2','-ffreestanding','-fno-builtin','-nostdlib','-nostartfiles',
           '-Wl,--gc-sections,--no-relax','-T',wsl(OUT/'link.ld'),'-I'+wsl(OUT),'-I'+wsl(FAT/'include'),
           wsl(OUT/'start.S'),wsl(REPO/'tests/c10_sd_cpu/rearm_prefix_main.c'),'-lgcc','-o',wsl(OUT/'app.elf')]
    step('firmware',build,60)
    step('objcopy',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',wsl(OUT/'app.elf'),wsl(OUT/'app.bin')],20)
    (OUT/'app.memh').write_text('@00300000\n'+''.join('%02x\n'%v for v in (OUT/'app.bin').read_bytes()))
    compile_cmd=baseline['steps'][0]['command'][:];compile_cmd[compile_cmd.index('--cd')+1]=wsl(OUT)
    runtime[runtime.index('--cd')+1]=wsl(OUT)
    runtime=[('+APP_PRIVATE_MEMH='+wsl(OUT/'app.memh')) if p.startswith('+APP_PRIVATE_MEMH=') else
             ('+BOOT='+wsl(OUT/'boot.memh')) if p.startswith('+BOOT=') else p for p in runtime]
    runtime[runtime.index('900s')]='400s'
    inputs=[windows(p) for p in lines if p.startswith('/mnt/')]
    inputs += [OUT/'start.S',OUT/'link.ld',OUT/'rearm_config.h',OUT/'app.elf',OUT/'app.memh',
               REPO/'tests/c10_sd_cpu/rearm_prefix_main.c']
    inputs += [windows(v) for k,v in values.items() if k in ['MODEL','RAW','QUANT','REFERENCE']]
    inputs += [windows(values['DATA'])/n for n in ['rgb.mem','feature.mem']]
    write(OUT/'PREPARED.json',dict(status='PREPARED_NOT_PASS',input_sha256={str(p):sha(p) for p in inputs},
          compile_command=compile_cmd,runtime_command=runtime,software_sample_crcs=dict(weight='%08x'%weight_crc,output='%08x'%output_crc),
          scope='Baremetal real CPU125/NPU50 clocks; original endpoint two op0/op1 generations with numeric Golden and retained shared DDR. SIM_ONLY input/model, verification-only GPIO supervisor request. Not FreeRTOS/Full74/multiframe camera/production rearm/BOARD.',
          budget='Compile360s; run400s. First failure stops. No production RTL edits; no folded candidate or EDA.'))
    shutil.copy2(OUT/'PREPARED.json',EVIDENCE/'PREPARED.json')


def execute(stage):
    manifest=read(OUT/'PREPARED.json')
    for p,digest in manifest['input_sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('prepared input changed '+p)
    if stage=='compile':
        result=step(stage,manifest['compile_command'],360)
        result['sim_sha256']=sha(OUT/'obj/sim');write(OUT/'compile.json',result)
    else:
        if sha(OUT/'obj/sim')!=read(OUT/'compile.json')['sim_sha256']:raise RuntimeError('model changed')
        result=step(stage,manifest['runtime_command'],420)
        text=(OUT/'run.log').read_text(errors='replace')
        passed=('C10_CPU_ACTUAL_PREFIX_REARM_PASS' in text and text.count('ACTUAL_PREFIX_FRAME_GOLDEN')==2
                and '%Error' not in text and '%Fatal' not in text)
        result.update(status='PASS_CPU_ACTUAL_PREFIX_TWO_GENERATIONS_NOT_FULL74' if passed else 'FAIL',
                      scope=manifest['scope'],prepared_sha256=sha(OUT/'PREPARED.json'),
                      final_markers=re.findall(r'^.*(?:C10_CPU_ACTUAL_PREFIX_REARM_PASS|ACTUAL_PREFIX_FRAME_GOLDEN|ACTUAL_ENDPOINT_RESET|ACTUAL_ENDPOINT_REARM).*$',text,re.M))
        write(OUT/'RESULT.json',result);write(EVIDENCE/'RESULT.json',result)
        shutil.copy2(OUT/'PREPARED.json',EVIDENCE/'PREPARED.json')
        if not passed:raise RuntimeError('actual rearm completion gate failed')
    print(json.dumps(result),flush=True)


def observe():
    manifest=read(OUT/'PREPARED.json')
    command=manifest['runtime_command'][:]
    command[command.index('./obj/sim')]=wsl(OUT/'observe_first')
    step('observe_first',command,60)


def archive_failure():
    failure=read(OUT/'run.json')
    if failure['status']!='FAIL':raise RuntimeError('expected retained first failure')
    result=dict(status='FAIL_TEST_REFERENCE_OFFSET_BEFORE_REARM',run=failure,
        prepared_sha256=sha(OUT/'PREPARED.json'),
        cause='RAW and quant match. First activation actual7f versus incorrectly indexed39. Frozen gold_offsets[0]/[1] are6553600/8192000, not0/1638400. The independent reference includes the6553600-byte preprocessing prefix. No RTL fix or assertion weakening.',
        observer=read(OUT/'observe_first.json'),production_rtl_changed=False)
    write(OUT/'RESULT.json',result)
    write(EVIDENCE/'RESULT_R1_FAILURE.json',result)
    for name in ['PREPARED.json','run.json','run.log','observe_first.json','observe_first.log','tb_graph74.sv','rearm_config.h']:
        shutil.copy2(OUT/name,EVIDENCE/('r1_'+name))


def archive():
    manifest=read(OUT/'PREPARED.json')
    result=read(OUT/'RESULT.json')
    compiled=read(OUT/'compile.json')
    if result['status']!='PASS_CPU_ACTUAL_PREFIX_TWO_GENERATIONS_NOT_FULL74':
        raise RuntimeError('actual prefix was not qualified')
    for path,digest in manifest['input_sha256'].items():
        if sha(Path(path))!=digest:raise RuntimeError('prepared input changed '+path)
    if (result['prepared_sha256']!=sha(OUT/'PREPARED.json') or
        compiled['sim_sha256']!=sha(OUT/'obj/sim') or
        result['log_sha256']!=sha(OUT/'run.log')):
        raise RuntimeError('successful run identity mismatch')
    names=['PREPARED.json','RESULT.json','compile.json','compile.log',
           'firmware.json','firmware.log','objcopy.json','objcopy.log','run.json','run.log',
           'sources.f','start.S','link.ld','rearm_config.h','tb_graph74.sv']
    for name in names:shutil.copy2(OUT/name,EVIDENCE/name)
    runtime_names=['boot.memh','app.elf','app.bin','app.memh','silu.mem',
                   'rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem','obj/sim']
    runtime={str(OUT/name):dict(bytes=(OUT/name).stat().st_size,sha256=sha(OUT/name))
             for name in runtime_names}
    for name in ['boot.memh','silu.mem','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem']:
        if sha(OUT/name)!=sha(BASE/name):raise RuntimeError('baseline runtime asset differs '+name)
    record=dict(status='PASS_ARCHIVE_IDENTITY_CHECK_NOT_NEW_SIMULATION',
        run_status=result['status'],source_commit=subprocess.check_output(
            ['git','-C',str(REPO),'rev-parse','HEAD'],text=True).strip(),
        archived_sha256={str(EVIDENCE/name):sha(EVIDENCE/name) for name in names},
        runtime_artifacts_post_run_verified=runtime,
        runtime_hash_scope='Post-run identities; Boot/ROM files also match the retained frozen baseline. No claim that missing pre-run runtime hashes were recorded retrospectively.',
        first_failure=read(EVIDENCE/'RESULT_R1_FAILURE.json')['status'],
        tools=dict(verilator=read(BASE/'RESULT.json')['verilator_version']),
        qualification=manifest['scope'],
        reproduce=['py tools/run_c10_actual_prefix_rearm.py '+stage+' --correct-reference'
                   for stage in ['prepare','compile','run','archive']],
        immutable_note='Existing step logs forbid accidental reruns. Preserve failed r1 archive/observer; no production RTL or firmware rearm API was changed.')
    write(EVIDENCE/'ARCHIVE.json',record)
    print(json.dumps(dict(status=record['status'],runtime_artifacts=len(runtime))),flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('stage',choices=['prepare','compile','run','observe','archive_failure','archive'])
    parser.add_argument('--correct-reference',action='store_true')
    args=parser.parse_args()
    if args.correct_reference:
        if read(EVIDENCE/'RESULT_R1_FAILURE.json')['status']!='FAIL_TEST_REFERENCE_OFFSET_BEFORE_REARM':raise RuntimeError('first failure not archived')
        OUT=OUT.with_name('actual_prefix_rearm_r2')
    if args.stage=='prepare':prepare()
    elif args.stage=='observe':observe()
    elif args.stage=='archive_failure':archive_failure()
    elif args.stage=='archive':archive()
    else:execute(args.stage)
