"""Join real CPU/FatFs/native SD loading to actual C10 op0, not a board test."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import time
import zlib

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl, windows
from run_c10_cpu_fatfs_slice import put16, directory, SLOTS

EXP=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments')
BASE=EXP/'deployment_r1/actual_prefix_rearm_r2'
SD=EXP/'deployment_r1/sd_weight_operator'
OUT=EXP/'deployment_r1/fatfs_actual_op0_r1'
EVIDENCE=REPO/'evidence/C10_FATFS_ACTUAL_OP0_20261030'
SW=REPO/'designs/v0.6.0-d750-175-camera-touch-integration/software'
SOC=SW.parent/'project/snapshot/source/soc'
FAT=REPO/'evidence/c10_firmware_build_20261029_r16/source/software/fatfs_cn'
TEST=REPO/'tests/c10_sd_cpu'
CASES=dict(nominal='CPU_FATFS_SD_ACTUAL_OP0_GOLDEN_PASS',
           bresp='CPU_FATFS_SD_ACTUAL_OP0_BRESP_REJECT_PASS',
           zero_corrupt='CPU_FATFS_SD_ACTUAL_OP0_ZERO_CRC_REJECT_PASS')


def step(name,cmd,budget):
    log=OUT/(name+'.log')
    if log.exists():raise RuntimeError('immutable step '+name)
    start=time.monotonic()
    with log.open('wb') as stream:
        try:code=subprocess.run(cmd,cwd=OUT,stdout=stream,stderr=subprocess.STDOUT,timeout=budget).returncode
        except subprocess.TimeoutExpired:code=None
    result=dict(status='PASS_PROCESS_ONLY' if code==0 else 'FAIL_TIMEOUT' if code is None else 'FAIL',
                exit_code=code,seconds=round(time.monotonic()-start,3),command=cmd,log_sha256=sha(log))
    write(OUT/(name+'.json'),result)
    print(json.dumps(result),flush=True)
    if code!=0:raise RuntimeError('first failure '+name)
    return result


def prepare():
    if read(BASE/'RESULT.json')['status']!='PASS_CPU_ACTUAL_PREFIX_TWO_GENERATIONS_NOT_FULL74':
        raise RuntimeError('actual CPU baseline not qualified')
    OUT.mkdir(exist_ok=False)
    model=EXP/'deployment_r1/sd_model_only/C10/MODEL.BIN'
    with model.open('rb') as stream:stream.seek(0x01800000);data=stream.read(1536)
    if len(data)!=1536 or not any(data[:432]) or any(data[1024:]):raise RuntimeError('payload identity')
    sectors={lba:bytearray(512) for lba in SLOTS}
    p=sectors[0];p[:3]=b'\xeb\x3c\x90';p[3:11]=b'C10OP0  '
    put16(p,11,512);p[13]=1;put16(p,14,1);p[16]=2;put16(p,17,512)
    put16(p,19,32768);p[21]=0xf8;put16(p,22,128);put16(p,24,32);put16(p,26,64)
    p[38]=0x29;p[54:62]=b'FAT16   ';p[510:512]=b'\x55\xaa'
    for cluster,nxt in [(0,0xfff8),(1,0xffff),(2,0xffff),(4,6),(6,0xffff)]:put16(sectors[1],cluster*2,nxt)
    directory(sectors[257],0,'C10        ',0x10,2)
    directory(sectors[289],0,'.          ',0x10,2);directory(sectors[289],32,'..         ',0x10,0)
    directory(sectors[289],64,'MODEL   SEG',0x20,4,1024)
    sectors[291][:]=data[:512];sectors[293][:]=data[512:1024]
    (OUT/'card_slots.memh').write_text(''.join('%02x\n'%v for lba in SLOTS for v in sectors[lba]))
    (OUT/'expected.bin').write_bytes(data)
    (OUT/'expected.memh').write_text(''.join('%02x\n'%v for v in data))
    card=EXP/'deployment_r1/cpu_fatfs_slice_r2/sd_fatfs_card_model.sv'
    qualified=read(REPO/'evidence/C10_CPU_FATFS_SLICE_20261030/PREPARED.json')
    if qualified['rtl_sha256'][str(card)]!=sha(card):raise RuntimeError('qualified SD card changed')
    shutil.copy2(card,OUT/card.name)
    prefix=(BASE/'tb_graph74.sv').read_text()
    body=prefix[:prefix.index(' reg request=0,consumed=0,irq_cleared=0;')]
    for a,b in [('.SD_DATA_CLK_HZ(50_000_000), .SD_IO_PIPELINE(1)', '.SD_DATA_CLK_HZ(6_250_000), .SD_IO_PIPELINE(0)'),
                ('.sdclk_o()', '.sdclk_o(sd_clk)'),('.sdcmd_io()', '.sdcmd_io(sd_cmd)'),
                ('.sddat_io()', '.sddat_io(sd_dat)'),('.inject_write_error(1\'b0)', '.inject_write_error(inject_bresp)')]:
        if body.count(a)!=1:raise RuntimeError('baseline anchor '+a)
        body=body.replace(a,b)
    numeric=prefix[prefix.index(' integer raw_count[0:1]'):prefix.index(' always@(posedge clk)begin')]
    numeric=numeric.replace('reg[31:0]marker=0,previous_marker=0;', '')
    numeric=numeric.replace('rearm numeric frame=%0d op=', 'FatFs op0 numeric op=').replace(',generation,op,index,', ',op,index,')
    numeric=numeric[:numeric.index(' function automatic[31:0] crc_static_weights;')]+numeric[numeric.index(' task automatic check_raw'):]
    (OUT/'tb_graph74.sv').write_text(body+numeric+(REPO/'tests/tb_c10_fatfs_op0_tail.sv').read_text())
    lines=(BASE/'sources.f').read_text().splitlines()
    lines=[p for p in lines if not p.endswith('/c10_frame_rearm.sv')]
    for field in ['input_sha256']:
        for path,digest in read(BASE/'PREPARED.json')[field].items():
            if sha(Path(path))!=digest:raise RuntimeError('baseline input changed '+path)
    binding=read(SD/'PREPARED.json')['rtl_inputs_sha256']
    for name in ['AXI2SD_init80.v','soc_axi_addr_decoder.v','axi32_dma_axis_adapter.v']:
        source=next(Path(p) for p in binding if Path(p).name==name)
        if sha(source)!=binding[str(source)]:raise RuntimeError('qualified SD production binding changed')
        match='AXI2SD.v' if name=='AXI2SD_init80.v' else name
        if sum(windows(p).name==match for p in lines)!=1:raise RuntimeError('source binding '+name)
        lines=[wsl(source) if windows(p).name==match else p for p in lines]
    lines=[wsl(OUT/'tb_graph74.sv') if p==wsl(BASE/'tb_graph74.sv') else p for p in lines]
    lines.append(wsl(OUT/card.name));(OUT/'sources.f').write_text('\n'.join(lines)+'\n')
    for name in ['boot.memh','silu.mem','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem']:
        target=OUT/name;target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(BASE/name,target)
    (OUT/'start.S').write_text((TEST/'fatfs_start.S').read_text().replace('li sp,0xf000','li sp,0x84210000'))
    (OUT/'link.ld').write_text((TEST/'fatfs_link.ld').read_text().replace('. = 0x2000;', '. = 0x84300000;').replace('. < 0xd000','. < 0x84340000'))
    reference=next(windows(p.split('=',1)[1]) for p in read(BASE/'PREPARED.json')['runtime_command'] if p.startswith('+REFERENCE='))
    with reference.open('rb') as stream:stream.seek(6553600);output_crc=zlib.crc32(stream.read(64))
    (OUT/'slice_config.h').write_text('#define SLICE_CRC 0x%08xu\n#define OUTPUT_CRC 0x%08xu\n'%(zlib.crc32(data),output_crc))
    software=[OUT/'start.S',TEST/'fatfs_op0_main.c',SW/'c10_payload.c',FAT/'drivers/sdio.c',
              FAT/'fs/fatfs/ff.c',FAT/'fs/fatfs/diskio.c',FAT/'runtime/memory.c']
    includes=[SW,OUT,SOC,FAT/'include',FAT/'drivers',FAT/'fs/fatfs']
    cmd=['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc','-march=rv32im_zicsr','-mabi=ilp32',
        '-mno-relax','-msmall-data-limit=0','-O2','-ffreestanding','-fno-builtin','-ffunction-sections','-fdata-sections',
        '-nostdlib','-nostartfiles','-Wl,--gc-sections,--no-relax,-Map='+wsl(OUT/'app.map'),'-T',wsl(OUT/'link.ld'),
        *['-I'+wsl(p) for p in includes],'-I/usr/include/newlib',*[wsl(p) for p in software],'-lgcc','-o',wsl(OUT/'app.elf')]
    step('firmware',cmd,60)
    step('objcopy',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',wsl(OUT/'app.elf'),wsl(OUT/'app.bin')],20)
    (OUT/'app.memh').write_text('@00300000\n'+''.join('%02x\n'%v for v in (OUT/'app.bin').read_bytes()))
    compile_cmd=read(BASE/'PREPARED.json')['compile_command'][:];compile_cmd[compile_cmd.index('--cd')+1]=wsl(OUT)
    runtime=read(BASE/'PREPARED.json')['runtime_command'][:];runtime[runtime.index('--cd')+1]=wsl(OUT)
    runtime=[p.replace(wsl(BASE),wsl(OUT)) for p in runtime];runtime[runtime.index('400s')]='500s'
    inputs=[windows(p) for p in lines if p.startswith('/mnt/')]+software+[OUT/'sources.f',OUT/'link.ld',OUT/'slice_config.h',OUT/'app.memh',OUT/'app.elf']
    inputs.extend(OUT/p for p in ['boot.memh','silu.mem','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem','card_slots.memh','expected.memh'])
    for p in runtime:
        if p.startswith('+') and '=' in p:
            k,v=p[1:].split('=',1)
            if k=='DATA':inputs.extend(windows(v)/n for n in ['rgb.mem','feature.mem'])
            elif k in ['MODEL','RAW','QUANT','REFERENCE']:inputs.append(windows(v))
    headers=[SW/'c10_payload.h',SOC/'soc_address_map.h',FAT/'include/soc.h',FAT/'fs/fatfs/ff.h',FAT/'fs/fatfs/ffconf.h',FAT/'fs/fatfs/diskio.h',FAT/'drivers/sdio.h']
    inputs.extend(headers)
    write(OUT/'PREPARED.json',dict(status='PREPARED_NOT_PASS',input_sha256={str(p):sha(p) for p in inputs},
        compile_command=compile_cmd,runtime_command=runtime,model_sha256=sha(model),payload_sha256=sha(OUT/'expected.bin'),
        payload_crc32='%08x'%zlib.crc32(data),cpu_uncached='0x94000000',dma_controller='0x14000000',c10_offset='0x04000000',
        scope='CPU125/NPU50 baremetal real FatFs/c10_payload/native SD pins/shared DMA/DDR model then actual op0;1536B1024DATA+512ZERO, fragmented clusters4->6. Other model/camera/Bias SIM_ONLY. Not full-model SD/FreeRTOS/Full74/BOARD.',
        hypothesis='Poisoned op0 weights must come from SD file via actual CPU FatFs and pass full CRC before actual compute; errors prevent start.',
        budget='One compile360s; each case500s/16M UI cycles; stop first unexpected failure. No production RTL edits or new EDA.'))


def identity():
    m=read(OUT/'PREPARED.json')
    for p,digest in m['input_sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('prepared input changed '+p)
    return m


def classify_private():
    failure=read(OUT/'nominal.json')
    text=(OUT/'nominal.log').read_text(errors='replace')
    if failure['status']!='FAIL' or 'unexpected CPU shared read 04300000' not in text:
        raise RuntimeError('only the preserved private-DDR monitor failure is recoverable here')
    history=OUT/'private_monitor_failure';history.mkdir(exist_ok=False)
    for name in ['PREPARED.json','compile.json','compile.log','nominal.json','nominal.log','tb_graph74.sv','sources.f']:
        shutil.copy2(OUT/name,history/name)
        if sha(OUT/name)!=sha(history/name):raise RuntimeError('failure archive copy mismatch '+name)
    shutil.copy2(OUT/'obj/sim',history/'sim')
    if sha(OUT/'obj/sim')!=sha(history/'sim'):raise RuntimeError('failed executable archive mismatch')
    old=(OUT/'tb_graph74.sv').read_text();anchor=' tri1 sd_cmd;tri1[3:0]sd_dat;wire sd_clk;'
    if old.count(anchor)!=1:raise RuntimeError('monitor boundary changed')
    (OUT/'tb_graph74.sv').write_text(old[:old.index(anchor)]+(REPO/'tests/tb_c10_fatfs_op0_tail.sv').read_text())
    m=read(OUT/'PREPARED.json');m['input_sha256'][str(OUT/'tb_graph74.sv')]=sha(OUT/'tb_graph74.sv')
    m['monitor_correction']=dict(cause='Original monitor rejected first application private-DDR fetch04300000, before any SD. CPU physical84300000 is controller04300000 by the existing address decoder.',
        change='Classify bounded test private DDR04200000..043fffff reads/writebacks separately from payload14000000 and output11140100. Keep exact payload range/CRC/count/Golden/negative assertions.',
        previous_prepared_sha256=sha(history/'PREPARED.json'),previous_sim_sha256=sha(history/'sim'),production_rtl_changed=False)
    write(OUT/'PREPARED.json',m)
    # Only step result files move; failed sources, logs and executable stay in history.
    # Existing generated code/object cache remains for Verilator incremental reuse.
    for name in ['compile.json','compile.log','nominal.json','nominal.log']:(OUT/name).unlink()
    print('PRIVATE_DDR_MONITOR_CORRECTED_FAILURE_PRESERVED_NO_DUT_EDIT',flush=True)


def execute(stage,case):
    m=identity()
    if stage=='compile':
        r=step('compile',m['compile_command'],360);r['sim_sha256']=sha(OUT/'obj/sim');write(OUT/'compile.json',r)
    else:
        if sha(OUT/'obj/sim')!=read(OUT/'compile.json')['sim_sha256']:raise RuntimeError('compiled model changed')
        cmd=m['runtime_command'][:]
        if case=='bresp':cmd.append('+inject_bresp')
        if case=='zero_corrupt':cmd.append('+corrupt_zero')
        if (OUT/'metrics.json').exists():raise RuntimeError('unarchived metrics')
        r=step(case,cmd,520)
        text=(OUT/(case+'.log')).read_text(errors='replace')
        passed=CASES[case] in text and '%Error' not in text and '%Fatal' not in text and (OUT/'metrics.json').exists()
        r.update(status='PASS_CPU_FATFS_SD_ACTUAL_OP0_CASE' if passed else 'FAIL_QUALIFICATION',case=case,
                 metrics=read(OUT/'metrics.json') if (OUT/'metrics.json').exists() else None,
                 prepared_sha256=sha(OUT/'PREPARED.json'),scope=m['scope'])
        if (OUT/'metrics.json').exists():shutil.move(str(OUT/'metrics.json'),str(OUT/(case+'_metrics.json')))
        write(OUT/(case+'.json'),r)
        if not passed:raise RuntimeError('first failed case '+case)


def archive():
    m=identity();cases={k:read(OUT/(k+'.json')) for k in CASES}
    if any(r['status']!='PASS_CPU_FATFS_SD_ACTUAL_OP0_CASE' for r in cases.values()):raise RuntimeError('incomplete cases')
    EVIDENCE.mkdir(exist_ok=False)
    names=['PREPARED.json','compile.json','compile.log','firmware.json','firmware.log','objcopy.json','objcopy.log',
           'sources.f','app.map','start.S','link.ld','slice_config.h','expected.bin','expected.memh','card_slots.memh','sd_fatfs_card_model.sv','tb_graph74.sv']
    for k in CASES:names.extend([k+'.json',k+'.log',k+'_metrics.json'])
    for name in names:shutil.copy2(OUT/name,EVIDENCE/name)
    first=OUT.with_name('fatfs_actual_op0_r1')
    history=OUT/'private_monitor_failure'
    if (read(history/'nominal.json')['log_sha256']!=sha(history/'nominal.log') or
        read(history/'compile.json')['sim_sha256']!=sha(history/'sim') or
        read(history/'PREPARED.json')['input_sha256'][str(OUT/'tb_graph74.sv')]!=sha(history/'tb_graph74.sv') or
        read(first/'compile.json')['log_sha256']!=sha(first/'compile.log')):
        raise RuntimeError('retained first-failure identity mismatch')
    for folder,prefix,files in [
        (first,'first_elaboration_', ['compile.json','compile.log','tb_graph74.sv','PREPARED.json']),
        (history,'first_private_monitor_', ['compile.json','compile.log','nominal.json','nominal.log','tb_graph74.sv','PREPARED.json'])]:
        for name in files:
            target=EVIDENCE/(prefix+name);shutil.copy2(folder/name,target)
            names.append(prefix+name)
    write(EVIDENCE/'RESULT.json',dict(status='PASS_CPU_FATFS_NATIVE_SD_DDR_ACTUAL_OP0_WITH_NEGATIVES',scope=m['scope'],
        cases=cases,logical_bytes=1536,data_bytes=1024,zero_bytes=512,crc32=m['payload_crc32'],
        input_sha256=m['input_sha256'],sim_sha256=sha(OUT/'obj/sim'),firmware_bytes=(OUT/'app.bin').stat().st_size,
        tool_version=read(EXP/'boot_read_ports_r1/full74/RESULT.json')['verilator_version'],
        archived_sha256={str(EVIDENCE/n):sha(EVIDENCE/n) for n in names},source_commit=subprocess.check_output(['git','-C',str(REPO),'rev-parse','HEAD'],text=True).strip(),
        first_failures=dict(elaboration='Diagnostic-only generation identifier was not defined; stopped1.813s before compiling a model. Corrected diagnostic format only.',
            execution=m.get('monitor_correction'),failed_executable=dict(path=str(history/'sim'),sha256=sha(history/'sim'))),
        reproduce='tools/run_c10_fatfs_actual_op0.py prepare/compile --revision r2; run --revision r2 --case nominal/bresp/zero_corrupt; archive --revision r2. Completed steps immutable; unchanged PASS must be reused.'))
    print('PASS_CPU_FATFS_NATIVE_SD_DDR_ACTUAL_OP0_WITH_NEGATIVES',flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('stage',choices=['prepare','compile','run','archive','classify_private'])
    p.add_argument('--case',choices=CASES,default='nominal');p.add_argument('--revision',choices=['r1','r2'],default='r1');a=p.parse_args()
    if a.revision=='r2':OUT=OUT.with_name('fatfs_actual_op0_r2')
    if a.stage=='prepare':prepare()
    elif a.stage=='classify_private':classify_private()
    elif a.stage=='archive':archive()
    else:execute(a.stage,a.case)
