"""Bounded, non-aliased full model transfer by actual CPU/FatFs/SD/DMA."""
import argparse
from pathlib import Path
import shutil
import subprocess
import time

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl
import run_c10_segment_window as window
import run_c10_model_cpu_fast as fast

OUT=window.EXP/'full_model_cpu_r3'
OBJ='/tmp/c10-full-model-cpu-20261030-r3-obj'


def step(name,command,markers=(),budget=240,cwd=OUT):
    window.OUT=OUT
    return window.step(name,command,markers,budget,cwd=cwd)


def replace_once(text,old,new):
    if text.count(old)!=1:raise RuntimeError('fixture anchor '+old)
    return text.replace(old,new)


def prepare():
    fast.identity()
    m=read(REPO/'evidence/C10_SEGMENTED_DEPLOYMENT_20261029/MANIFEST.json')
    if sha(Path(m['source']))!=m['source_sha256']:raise RuntimeError('model source changed')
    if (len(m['segments'])!=687 or m['logical_bytes']!=72378368 or
        m['explicit_zero_bytes']!=54035456):raise RuntimeError('model contract')
    OUT.mkdir(exist_ok=False)
    sources=[Path(p) for p in read(fast.OUT/'PREPARED.json')['source_sha256']
             if Path(p).suffix in ['.sv','.v'] and Path(p).name!='tb_segment_window.sv']
    fixture=next(p for p in sources if p.name=='shared_dma_fixture.sv')
    text=fixture.read_text()
    text=replace_once(text,'integer cycles=0,aw_count=0,',
        'longint unsigned cycles=0; integer aw_count=0,')
    text=replace_once(text,'reg [7:0] mem[0:1048575];',
        "localparam MODEL_BASE=32'h12800000, MODEL_END=32'h16d06800;\n reg [7:0] mem[0:72378431];")
    text=replace_once(text,"waddr<=awaddr&20'hfffff;",'waddr<=awaddr-MODEL_BASE+32;')
    text=replace_once(text,"raddr<=araddr&20'hfffff;",'raddr<=araddr-MODEL_BASE+32;')
    text=replace_once(text,"mem[(waddr+k)&20'hfffff]",'mem[waddr+k]')
    text=replace_once(text,"mem[(raddr+k)&20'hfffff]",'mem[raddr+k]')
    text=replace_once(text,'if(wactive)$fatal(1,"AW while write busy");',
        'if(wactive)$fatal(1,"AW while write busy");\n'
        '    if(awaddr<MODEL_BASE || {1\'b0,awaddr}+(awlen+1)*32>MODEL_END)$fatal(1,"AW outside full model");')
    text=replace_once(text,'if(ractive)$fatal(1,"AR while read busy");',
        'if(ractive)$fatal(1,"AR while read busy");\n'
        '    if(araddr<MODEL_BASE || {1\'b0,araddr}+(arlen+1)*32>MODEL_END)$fatal(1,"AR outside full model");')
    # The protocol and delays remain those qualified by the exact window test.
    (OUT/'shared_dma_fixture.sv').write_text(text)
    sources=[OUT/'shared_dma_fixture.sv' if p==fixture else p for p in sources]
    top=(fast.OUT/'tb_segment_window.sv').read_text().split(' wire[31:0]card_commands,card_sectors;')[0]
    top=replace_once(top,'module tb_segment_window;','module tb_full_model;')
    (OUT/'tb_full_model.sv').write_text(top+(REPO/'tests/tb_c10_full_model_tail.sv').read_text())
    sources.append(OUT/'tb_full_model.sv')
    (OUT/'sources.f').write_text('\n'.join(wsl(p) for p in sources)+'\n')
    spans=m['segments'][2:]+m['segments'][:2]
    for name,values in [('span_addr',[0x12800000+s['offset'] for s in spans]),
                        ('span_size',[s['bytes']//4 for s in spans]),
                        ('span_kind',[int(s['kind']=='ZERO') for s in spans])]:
        (OUT/(name+'.memh')).write_text(''.join('%08x\n'%v for v in values))
    sw=window.SW;fat=window.FAT;test=window.TEST
    inputs=sources+[sw/'c10_payload.c',sw/'c10_payload.h',sw/'c10_model_segments.h',
        test/'full_model_main.c',test/'fatfs_start.S',test/'fatfs_link.ld',
        REPO/'tests/tb_c10_full_model_tail.sv',REPO/'tools/run_c10_full_model_cpu.py',
        *[fat/p for p in ['drivers/sdio.c','drivers/sdio.h','include/soc.h','fs/fatfs/ff.c',
                         'fs/fatfs/ff.h','fs/fatfs/ffconf.h','fs/fatfs/diskio.c','runtime/memory.c']],
        *[OUT/(n+'.memh') for n in ['span_addr','span_size','span_kind']]]
    write(OUT/'PREPARED.json',{'status':'PREPARED_NOT_PASS',
        'git_head':subprocess.check_output(['git','rev-parse','HEAD'],cwd=REPO,text=True).strip(),
        'input_sha256':{str(p):sha(p) for p in inputs},'card':read(fast.OUT/'PREPARED.json')['card'],
        'model':{'path':m['source'],'sha256':m['source_sha256'],'bytes':m['logical_bytes']},
        'scope':'BAREMETAL_CPU125_REAL_FATFS_NATIVE_SD_SHARED_DMA_FULL_ADDRESS_DDR_MODEL_ONLY_NO_NPU_FREERTOS_BOARD',
        'ddr_range':['0x12800000','0x16d067ff'],'cpu_uncached_range':['0x92800000','0x96d067ff'],
        'oracle':'MODEL.BIN only in independent expected array; DUT DDR starts A5. All DATA/ZERO supplied by real CPU/SD/AXI.',
        'budget':'One compile240s; one nominal run10800s/3.5B cycles. Stop first failed assertion or >5M cycles without actual transport. No PDS.'})


def identity():
    m=read(OUT/'PREPARED.json')
    for p,digest in m['input_sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('input changed '+p)
    for kind in ['card','model']:
        if sha(Path(m[kind]['path']))!=m[kind]['sha256']:raise RuntimeError(kind+' changed')
    return m


def build():
    identity();sw=window.SW;fat=window.FAT;test=window.TEST
    flags=['-march=rv32im_zicsr','-mabi=ilp32','-mno-relax','-msmall-data-limit=0','-O2',
           '-ffreestanding','-fno-builtin','-ffunction-sections','-fdata-sections']
    includes=['-I'+wsl(p) for p in [sw,OUT,window.SOC,fat/'include',fat/'drivers',fat/'fs/fatfs']]
    step('firmware_build',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc',*flags,*includes,
        '-I/usr/include/newlib','-nostdlib','-nostartfiles','-Wl,--gc-sections,--no-relax,-Map='+wsl(OUT/'firmware.map'),
        '-T',wsl(test/'fatfs_link.ld'),wsl(test/'fatfs_start.S'),wsl(test/'full_model_main.c'),wsl(sw/'c10_payload.c'),
        *[wsl(fat/p) for p in ['drivers/sdio.c','fs/fatfs/ff.c','fs/fatfs/diskio.c','runtime/memory.c']],
        '-lgcc','-o',wsl(OUT/'firmware.elf')])
    step('objcopy',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',wsl(OUT/'firmware.elf'),wsl(OUT/'firmware.bin')])
    data=(OUT/'firmware.bin').read_bytes();data+=bytes(-len(data)%4)
    if len(data)>=0xb000:raise RuntimeError('Boot image stack overlap')
    (OUT/'boot.memh').write_text('@00000800\n'+''.join('%08x\n'%int.from_bytes(data[i:i+4],'little') for i in range(0,len(data),4)))
    write(OUT/'FIRMWARE.json',{'status':'BUILD_ONLY','bytes':len(data),
          'sha256':{str(OUT/n):sha(OUT/n) for n in ['firmware.elf','firmware.bin','firmware.map','boot.memh']}})
    step('compile',['wsl','-d','Ubuntu-A','--','verilator','--binary','--timing','--assert',
        '-Wno-fatal','-j','4','--top-module','tb_full_model','-Mdir',OBJ,'-o','sim',
        '-CFLAGS','-O3','+incdir+'+wsl(window.SOC),'-f',wsl(OUT/'sources.f')])
    step('sim_hash',['wsl','-d','Ubuntu-A','--','sha256sum',OBJ+'/sim'])


def execute():
    m=identity();cwd=OUT/'nominal';cwd.mkdir(exist_ok=False)
    for p,digest in read(OUT/'FIRMWARE.json')['sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('firmware identity '+p)
    for name in ['boot','span_addr','span_size','span_kind']:shutil.copy2(OUT/(name+'.memh'),cwd/(name+'.memh'))
    write(OUT/'RUNNING.json',{'status':'RUNNING_NOT_PASS','started_epoch':time.time(),'budget_seconds':10800,
                             'scope':m['scope'],'result':str(OUT/'nominal.json')})
    row=step('nominal',['wsl','-d','Ubuntu-A','--cd',wsl(cwd),'--','timeout','--signal=TERM',
        '--kill-after=5s','10800s',OBJ+'/sim','+SD_IMAGE='+wsl(Path(m['card']['path'])),
        '+MODEL='+wsl(Path(m['model']['path']))],['CPU_SD_FULL_MODEL_PARTS_PASS'],10820,cwd)
    metrics=read(cwd/'metrics.json')
    if ((cwd/'qualification.done').read_text().strip()!='CPU_SD_FULL_MODEL_PARTS_PASS' or
        metrics['verified_bytes']!=72378368 or metrics['sd_words']!=4585728 or
        metrics['zero_words']!=13508864 or metrics['crc_reads']!=18094592 or metrics['phases']!=3):
        raise RuntimeError('independent full model completion')
    row.update(status='PASS_BAREMETAL_CPU_NATIVE_SD_FULL_MODEL_PARTS_DDR_MODEL',metrics=metrics)
    write(OUT/'RESULT.json',row)
    write(OUT/'RUNNING.json',{'status':'ENDED_SEE_RESULT','result':str(OUT/'RESULT.json')})


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('stage',choices=['prepare','build','run'])
    args=p.parse_args();{'prepare':prepare,'build':build,'run':execute}[args.stage]()
