"""CPU/FatFs seeks in the full compact model via native SD pins, not full deployment."""
import argparse
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import time
import zlib

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl
from run_c10_cpu_fatfs_slice import directory, put16, put32
from modelsim_result_gate import result_gate

EXP = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments')
OUT = EXP/'deployment_r1/native_full_card_r1'
CPU = EXP/'deployment_r1/payload_crc_r1'
SW = REPO/'designs/v0.6.0-d750-175-camera-touch-integration/software'
SOC = SW.parent/'project/snapshot/source/soc'
FAT = REPO/'evidence/c10_firmware_build_20261029_r16/source/software/fatfs_cn'
TEST = REPO/'tests/c10_sd_cpu'
BIN = Path('A:/modletech64_2020.4/win64')
EVIDENCE = REPO/'evidence/C10_NATIVE_MODEL_CARD_20261030'
VOBJ = '/tmp/c10-native-full-card-20261030-r3-observer-obj'
CASES = {'nominal':'CPU_FULL_MODEL_CARD_SEEK_PASS',
         'bresp':'CPU_FULL_MODEL_CARD_BRESP_REJECT_PASS',
         'corrupt':'CPU_FULL_MODEL_CARD_CRC_REJECT_PASS'}


def step(name, command, budget=240, markers=(), cwd=None):
    if cwd is None: cwd=OUT
    log = OUT/(name+'.log')
    if log.exists(): raise RuntimeError('immutable result: '+name)
    start = time.monotonic()
    with log.open('wb') as stream:
        try:
            code = subprocess.run(list(map(str,command)),cwd=cwd,stdout=stream,
                                  stderr=subprocess.STDOUT,timeout=budget).returncode
        except subprocess.TimeoutExpired:
            code = None
    text = log.read_text(errors='replace')
    passed = code == 0 and all(m in text for m in markers) and '** Error' not in text
    row = {'status':'PASS_PROCESS_AND_MARKERS' if passed else 'FAIL','exit_code':code,
           'seconds':round(time.monotonic()-start,3),'command':list(map(str,command)),
           'cwd':str(cwd),'log_sha256':sha(log),'markers':list(markers)}
    write(OUT/(name+'.json'),row)
    print(json.dumps(row),flush=True)
    if not passed: raise RuntimeError('first failure '+name+'\n'+text[-1800:])
    return row


def image(compact):
    """Same fragmented FAT16 layout as the qualified HOST test, now SD sectors."""
    size = compact.stat().st_size
    clusters = (size+4095)//4096
    path = OUT/'fat16.img'
    with path.open('wb') as dst:
        dst.truncate(131072*512)
        p = bytearray(512)
        p[:3]=b'\xeb\x3c\x90';p[3:11]=b'C10MODEL'
        put16(p,11,512);p[13]=8;put16(p,14,1);p[16]=2;put16(p,17,512)
        p[21]=0xf8;put16(p,22,64);put32(p,32,131072);p[38]=0x29
        p[54:62]=b'FAT16   ';p[510:512]=b'\x55\xaa'
        dst.write(p)
        fat = bytearray(64*512)
        struct.pack_into('<HHH',fat,0,0xfff8,0xffff,0xffff)
        for i in range(clusters):
            struct.pack_into('<H',fat,(4+2*i)*2,0xffff if i==clusters-1 else 6+2*i)
        for lba in [1,65]:dst.seek(lba*512);dst.write(fat)
        root=bytearray(512);directory(root,0,'C10        ',0x10,2)
        dst.seek(129*512);dst.write(root)
        sub=bytearray(512);directory(sub,0,'.          ',0x10,2)
        directory(sub,32,'..         ',0x10,0);directory(sub,64,'MODEL   SEG',0x20,4,size)
        dst.seek(161*512);dst.write(sub)
        with compact.open('rb') as src:
            for i in range(clusters):
                data=src.read(4096)
                if len(data)!=(4096 if i<clusters-1 else size-i*4096):
                    raise RuntimeError('short compact input')
                dst.seek((161+(2+2*i)*8)*512);dst.write(data)
    # Independently walk the FAT chain and reconstruct all file bytes.
    import hashlib
    digest=hashlib.sha256();remaining=size;cluster=4;visited=set()
    with path.open('rb') as src:
        while remaining:
            if cluster in visited or not 4<=cluster<16384:raise RuntimeError('bad FAT chain')
            visited.add(cluster)
            src.seek((161+(cluster-2)*8)*512)
            n=min(remaining,4096);data=src.read(n)
            if len(data)!=n:raise RuntimeError('short card image')
            digest.update(data);remaining-=n
            src.seek(512+cluster*2);cluster=struct.unpack('<H',src.read(2))[0]
    if digest.hexdigest()!=sha(compact) or cluster!=0xffff or len(visited)!=clusters:
        raise RuntimeError('FAT reconstruction mismatch')
    return {'path':str(path),'bytes':path.stat().st_size,'sha256':sha(path),
            'file_bytes':size,'file_sha256':digest.hexdigest(),'clusters':clusters,
            'layout':'FAT16,8 sectors/cluster,4->6->8..., two identical FATs; image holes represent actual zero SD sectors, not omitted DDR ZERO initialization.'}


def prepare():
    OUT.mkdir(exist_ok=False)
    if read(REPO/'evidence/C10_PAYLOAD_CRC_20261030/RESULT.json')['status']!='PASS_CPU_CRC_OPTIMIZATION_NOT_FULL_MODEL_SD':
        raise RuntimeError('CPU CRC qualification missing')
    manifest=read(REPO/'evidence/C10_SEGMENTED_DEPLOYMENT_20261029/MANIFEST.json')
    compact=EXP/'deployment_r1/segmented_r2/C10/MODEL.SEG'
    if sha(compact)!=manifest['compact_sha256']:raise RuntimeError('compact model hash changed')
    if OUT.name!='native_full_card_r1':
        first=read(OUT.with_name('native_full_card_r1')/'PREPARED.json')
        disk=first['card']
        if sha(Path(disk['path']))!=disk['sha256'] or disk['file_sha256']!=sha(compact):
            raise RuntimeError('original immutable card identity')
    else:
        disk=image(compact)
    offsets=[2764800,compact.stat().st_size-4096]
    samples=[]
    with compact.open('rb') as src:
        for offset in offsets:src.seek(offset);samples.append(src.read(4096))
    (OUT/'expected.bin').write_bytes(b''.join(samples))
    (OUT/'expected.memh').write_text(''.join('%02x\n'%v for v in b''.join(samples)))
    (OUT/'model_seek_config.h').write_text(
        '#define MODEL_FILE_BYTES %du\n#define MODEL_WEIGHT_OFFSET %du\n#define MODEL_TAIL_OFFSET %du\n'
        '#define MODEL_WEIGHT_CRC UINT32_C(0x%08x)\n#define MODEL_TAIL_CRC UINT32_C(0x%08x)\n'%
        (compact.stat().st_size,*offsets,*[zlib.crc32(p) for p in samples]))
    template=EXP/'deployment_r1/cpu_fatfs_slice_r2/sd_fatfs_card_model.sv'
    qualified=read(REPO/'evidence/C10_CPU_FATFS_SLICE_20261030/PREPARED.json')['rtl_sha256'][str(template)]
    if sha(template)!=qualified:raise RuntimeError('qualified native SD template changed')
    card=template.read_text()
    old=' reg[7:0]payload[0:3071];initial $readmemh("card_slots.memh",payload);'
    new=''' reg[7:0]payload[0:511];integer image_fd,image_bytes;string image_path;
 initial begin
  if(!$value$plusargs("SD_IMAGE=%s",image_path))$fatal(1,"missing SD_IMAGE");
  image_fd=$fopen(image_path,"rb");if(!image_fd)$fatal(1,"missing SD image");
  if($fseek(image_fd,0,2)!=0)$fatal(1,"SD image seek");
  image_bytes=$ftell(image_fd);if(image_bytes!=67108864)$fatal(1,"SD capacity mismatch");
 end'''
    if card.count(old)!=1:raise RuntimeError('SD template data anchor')
    card=card.replace(old,new).replace('module sd_fatfs_card_model(', 'module sd_file_card_model(')
    start=card.index('   slot=0;');end=card.index('   count=switch_status?',start)
    card=card[:start]+'''   if(!switch_status)begin
    if(lba<0||lba>=image_bytes/512)$fatal(1,"SD LBA out of bounds %0d",lba);
    if($fseek(image_fd,lba*512,0)!=0||$fread(payload,image_fd)!=512)
     $fatal(1,"SD sector read failed LBA=%0d",lba);
   end
'''+card[end:]
    card=card.replace('value=payload[slot*512+n/2]','value=payload[n/2]')
    if OUT.name!='native_full_card_r1':
        # Independent CMD reception permits CMD12 while DAT is active.
        card=card.replace(' reg cmd_oe=0', ' reg multi_active=0;integer next_lba=0;\n reg cmd_oe=0')
        card=card.replace('input integer lba);','input integer lba,input bit cancellable);')
        anchor='  begin\n   if(!switch_status)begin'
        if card.count(anchor)!=1:raise RuntimeError('block-data scope anchor')
        card=card.replace(anchor,'  begin : transfer\n   if(!switch_status)begin')
        card=card.replace('   #3;dat_oe=1;', '   if(cancellable&&!multi_active)disable transfer;\n   #3;dat_oe=1;')
        card=card.replace('block_data(1,arg[31],0);','block_data(1,arg[31],0,0);')
        card=card.replace('17: begin response(17,0,0);block_data(0,0,arg);end',
            '''17: begin
     if(multi_active)$fatal(1,"CMD17 during multi read");
     response(17,0,0);block_data(0,0,arg,0);
    end
    18: begin
     if(multi_active)$fatal(1,"Repeated CMD18 before CMD12");
     response(18,0,0);next_lba=arg;multi_active=1;
    end
    12: begin
     if(!multi_active)$fatal(1,"CMD12 without CMD18");
     multi_active=0;response(12,0,0);
    end''')
        card=card.replace('7,12,16,55:', '7,16,55:')
        card=card.replace(' initial forever begin', ''' initial forever begin
  wait(rst_n&&multi_active);
  block_data(0,0,next_lba,1);
  next_lba=next_lba+1;
 end
 initial forever begin''')
    if OUT.name in ['native_full_card_r4','native_full_card_r5']:
        card=card.replace('reg multi_active=0;integer next_lba=0;',
                          'reg multi_active=0;integer next_lba=0,read_generation=0;')
        card=card.replace('input bit cancellable);','input bit cancellable,input integer token);')
        card=card.replace('cancellable&&!multi_active','cancellable&&(!multi_active||token!=read_generation)')
        # CMD12 terminates an in-flight data block, not just the next gap.
        cancel='if(cancellable&&(!multi_active||token!=read_generation))begin dat_oe=0;dat_out=15;disable transfer;end'
        if OUT.name=='native_full_card_r5':cancel+='\n'
        card=card.replace('    @(posedge clk);#3;', '    @(posedge clk);#3;'+cancel)
        card=card.replace('block_data(1,arg[31],0,0);','block_data(1,arg[31],0,0,0);')
        card=card.replace('block_data(0,0,arg,0);','block_data(0,0,arg,0,0);')
        card=card.replace('response(18,0,0);next_lba=arg;multi_active=1;',
                          'response(18,0,0);read_generation++;next_lba=arg;multi_active=1;')
        card=card.replace('multi_active=0;response(12,0,0);',
                          'multi_active=0;read_generation++;response(12,0,0);')
        card=card.replace('''  wait(rst_n&&multi_active);
  block_data(0,0,next_lba,1);
  next_lba=next_lba+1;''','''  integer token;
  wait(rst_n&&multi_active);token=read_generation;
  block_data(0,0,next_lba,1,token);
  if(token==read_generation)next_lba=next_lba+1;''')
    (OUT/'sd_file_card_model.sv').write_text(card)
    prefix=(CPU/'tb_crc_cpu.sv').read_text().split(' // SIM_ONLY real-weight preload, exclusively a CPU/DDR readback cost test.')[0]
    if prefix.count('module tb_crc_cpu;')!=1:raise RuntimeError('CPU template changed')
    (OUT/'tb_model_seek.sv').write_text(prefix.replace('module tb_crc_cpu;','module tb_model_seek;')+
                                     (REPO/'tests/tb_c10_model_seek_tail.sv').read_text())
    sources=[SW/'c10_payload.c',SW/'c10_payload.h',SOC/'soc_address_map.h',
             TEST/'fatfs_model_seek_main.c',TEST/'fatfs_start.S',TEST/'fatfs_link.ld',
             FAT/'drivers/sdio.c',FAT/'fs/fatfs/ff.c',FAT/'fs/fatfs/diskio.c',FAT/'runtime/memory.c',
             FAT/'fs/fatfs/ff.h',FAT/'fs/fatfs/ffconf.h',FAT/'include/soc.h',
             OUT/'model_seek_config.h',OUT/'tb_model_seek.sv',OUT/'sd_file_card_model.sv',
             OUT/'expected.bin',OUT/'expected.memh',CPU/'PREPARED.json',CPU/'compile.json']
    sha_inputs={str(p):sha(p) for p in sources}
    sha_inputs.update(read(CPU/'PREPARED.json')['sha256'])
    write(OUT/'PREPARED.json',{'status':'PREPARED_NOT_PASS','sha256':sha_inputs,
          'card':disk,'compact_path':str(compact),'sample_offsets':offsets,
          'sample_crc32':['%08x'%zlib.crc32(p) for p in samples],
          'scope':'Baremetal CPU125 real ff.c/diskio/sdio, native SD command/data/CRC7/CRC16 pins, file-backed complete18MB MODEL.SEG, two4KiB windows via shared DMA/DDR and uncached CPU CRC. Not full model DDR deployment, FreeRTOS, NPU, FatFs board, or BOARD.',
          'budget':'One small top/card compile reusing frozen real CPU/DDR library;240s/12M cycles per normal/BRESP/CRC case. Stop first unexpected failure.'})


def identity():
    m=read(OUT/'PREPARED.json')
    for p,digest in m['sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('input changed '+p)
    if sha(Path(m['card']['path']))!=m['card']['sha256']:raise RuntimeError('SD image changed')
    return m


def build():
    identity()
    common=['-march=rv32im_zicsr','-mabi=ilp32','-mno-relax','-msmall-data-limit=0','-O2',
            '-ffreestanding','-fno-builtin','-ffunction-sections','-fdata-sections']
    cc=['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc']
    includes=['-I'+wsl(p) for p in [SW,OUT,SOC,FAT/'include',FAT/'drivers',FAT/'fs/fatfs']]
    step('start',cc+common+['-c',wsl(TEST/'fatfs_start.S'),'-o',wsl(OUT/'start.o')])
    step('main',cc+common+includes+['-I/usr/include/newlib','-include',wsl(SW/'c10_payload.c'),
         '-c',wsl(TEST/'fatfs_model_seek_main.c'),'-o',wsl(OUT/'main.o')])
    step('firmware',cc+common+includes+['-I/usr/include/newlib','-nostdlib','-nostartfiles',
         '-Wl,--gc-sections,--no-relax,-Map='+wsl(OUT/'firmware.map'),'-T',wsl(TEST/'fatfs_link.ld'),
         wsl(OUT/'start.o'),wsl(OUT/'main.o'),*[wsl(FAT/p) for p in
         ['drivers/sdio.c','fs/fatfs/ff.c','fs/fatfs/diskio.c','runtime/memory.c']],'-lgcc','-o',wsl(OUT/'firmware.elf')])
    step('objcopy',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',
         wsl(OUT/'firmware.elf'),wsl(OUT/'firmware.bin')])
    data=(OUT/'firmware.bin').read_bytes();data+=bytes(-len(data)%4)
    if len(data)>=0xb000:raise RuntimeError('Boot stack reserve exceeded')
    (OUT/'boot.memh').write_text('@00000800\n'+''.join('%08x\n'%int.from_bytes(data[i:i+4],'little') for i in range(0,len(data),4)))
    write(OUT/'FIRMWARE.json',{'status':'BUILD_ONLY','bytes':len(data),'sha256':{str(OUT/n):sha(OUT/n) for n in ['firmware.elf','firmware.bin','boot.memh','firmware.map']}})
    ini=OUT/'modelsim.ini';ini.write_text('[Library]\nwork = '+(OUT/'work').as_posix()+'\nfrozen = '+(CPU/'work').as_posix()+'\n')
    step('vlib',[BIN/'vlib.exe','work'])
    step('compile',[BIN/'vlog.exe','-sv','-modelsimini',ini,'-work','work','+incdir+'+str(SOC),
         OUT/'sd_file_card_model.sv',OUT/'tb_model_seek.sv'])


def execute(case):
    m=identity()
    for p,digest in read(OUT/'FIRMWARE.json')['sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('firmware changed')
    cwd=OUT/case;cwd.mkdir(exist_ok=False)
    for name in ['boot.memh','expected.memh']:shutil.copy2(OUT/name,cwd/name)
    flags={'nominal':[],'bresp':['+inject_bresp'],'corrupt':['+corrupt']}[case]
    row=step(case,[BIN/'vsim.exe','-batch','-modelsimini',OUT/'modelsim.ini','-L','frozen',
         '-onfinish','stop','work.tb_model_seek','+SD_IMAGE='+Path(m['card']['path']).as_posix(),
         *flags,'-do',result_gate(CASES[case],cwd/'qualification.done')],
         markers=[CASES[case]],cwd=cwd)
    if '** Fatal' in (OUT/(case+'.log')).read_text(errors='replace') or (cwd/'qualification.done').read_text().strip()!=CASES[case]:
        raise RuntimeError('RTL result gate failure')
    row.update(status='PASS_CPU_NATIVE_SD_MODEL_FILE_WINDOW_NOT_FULL_DEPLOYMENT',metrics=read(cwd/'metrics.json'))
    write(OUT/(case+'.json'),row)


def compile_verilator():
    identity()
    first=read(OUT/'nominal.json')
    if first['status'] not in ['PASS_CPU_NATIVE_SD_MODEL_FILE_WINDOW_NOT_FULL_DEPLOYMENT','FAIL']:
        raise RuntimeError('first run the same source on ModelSim')
    sources=read(CPU/'PREPARED.json')['rtl_sources']
    sources=[Path(p) for p in sources if Path(p).name!='tb_crc_cpu.sv']
    tb=(OUT/'tb_model_seek.sv').read_text()
    anchor='$fatal(1,"Firmware fault %h",marker);'
    if tb.count(anchor)!=1:raise RuntimeError('diagnostic fatal anchor')
    tb=tb.replace(anchor,'''begin
   integer mismatches;
   mismatches=0;
   for(integer i=0;i<8192;i++)if(ram.mem['h20600+i]!==expected[i])begin
    if(mismatches<16)$display("DDR_FIRST_DIFF byte=%0d actual=%h expected=%h",i,ram.mem['h20600+i],expected[i]);
    mismatches++;
   end
   $display("DDR_DIFF_COUNT=%0d",mismatches);
   $writememh("failed_ddr.memh",ram.mem,'h20600,'h225ff);
   $fatal(1,"Firmware fault %h",marker);
  end''')
    observer='''
 integer dbg_word=0,dbg_byte=0,word_diffs=0,byte_diffs=0;
 always@(posedge ui_clk)if(rst_n)begin
  if(dma_w2_tvalid_o&&dma_w2_tready_i)begin
   for(integer lane=0;lane<4;lane++)if(dma_w2_tdata_o[lane*8+:8]!==expected[dbg_word*4+lane])begin
    if(word_diffs<16)$display("W2_FIRST_DIFF byte=%0d actual=%h expected=%h",dbg_word*4+lane,dma_w2_tdata_o[lane*8+:8],expected[dbg_word*4+lane]);
    word_diffs++;
   end
   dbg_word++;
  end
  if(cpu.u_peripherals.u_axi2sd.sd_outen&&cpu.u_peripherals.u_axi2sd.dma_mode_q)begin
   if(cpu.u_peripherals.u_axi2sd.sd_outbyte!==expected[dbg_byte])begin
    if(byte_diffs<16)$display("SD_FIRST_DIFF byte=%0d actual=%h expected=%h",dbg_byte,cpu.u_peripherals.u_axi2sd.sd_outbyte,expected[dbg_byte]);
    byte_diffs++;
   end
   dbg_byte++;
  end
 end
'''
    (OUT/'tb_model_seek_observer.sv').write_text(tb.rsplit('endmodule',1)[0]+observer+'endmodule\n')
    write(OUT/'OBSERVER.json',{'source_sha256':sha(OUT/'tb_model_seek.sv'),
        'observer_sha256':sha(OUT/'tb_model_seek_observer.sv'),
        'scope':'Read-only SD byte/W2/DDR first-difference instrumentation; all original stimuli and CRC/fatal assertions retained.'})
    sources.extend([OUT/'sd_file_card_model.sv',OUT/'tb_model_seek_observer.sv'])
    (OUT/'verilator_sources.f').write_text('\n'.join(wsl(p) for p in sources)+'\n')
    step('verilator_version',['wsl','-d','Ubuntu-A','--','verilator','--version'])
    step('verilator_compile',['wsl','-d','Ubuntu-A','--','verilator','--binary','--timing',
         '--public-flat-rw','-Wno-fatal','-j','4','--top-module','tb_model_seek',
         '-Mdir',VOBJ,'-o','sim','+incdir+'+wsl(SOC),'-f',wsl(OUT/'verilator_sources.f')],budget=240)
    step('verilator_sim_hash',['wsl','-d','Ubuntu-A','--','sha256sum',VOBJ+'/sim'])


def run_verilator(case):
    m=identity()
    compile_result=OUT/'verilator_compile_bound.json'
    if not compile_result.exists():compile_result=OUT/'verilator_compile.json'
    if read(compile_result)['status']!='PASS_PROCESS_AND_MARKERS':
        raise RuntimeError('Verilator compile incomplete')
    cwd=OUT/('verilator_'+case);cwd.mkdir(exist_ok=False)
    for name in ['boot.memh','expected.memh']:shutil.copy2(OUT/name,cwd/name)
    flags={'nominal':[],'bresp':['+inject_bresp'],'corrupt':['+corrupt']}[case]
    row=step('verilator_'+case,['wsl','-d','Ubuntu-A','--cd',wsl(cwd),'--',
         'timeout','--signal=TERM','--kill-after=5s','240s',VOBJ+'/sim',
         '+SD_IMAGE='+wsl(Path(m['card']['path'])),*flags],markers=[CASES[case]],budget=250)
    if (cwd/'qualification.done').read_text().strip()!=CASES[case]:raise RuntimeError('missing Verilator qualification')
    row.update(status='PASS_CPU_NATIVE_SD_MODEL_FILE_WINDOW_NOT_FULL_DEPLOYMENT',metrics=read(cwd/'metrics.json'))
    write(OUT/('verilator_'+case+'.json'),row)


def compile_verilator_bound():
    identity()
    failure=read(OUT/'verilator_compile.json')
    if failure['status']!='FAIL' or 'defparam with more than one dot' not in (OUT/'verilator_compile.log').read_text(errors='replace'):
        raise RuntimeError('only the preserved unsupported hierarchy defparam is handled')
    tb=(OUT/'tb_model_seek_observer.sv').read_text()
    anchor=' defparam cpu.u_peripherals.u_axi2sd.INIT_PRECLOCKS=80;'
    if tb.count(anchor)!=1:raise RuntimeError('defparam anchor')
    (OUT/'tb_model_seek_observer_bound.sv').write_text(tb.replace(anchor,''))
    sources=[Path(p) for p in read(CPU/'PREPARED.json')['rtl_sources'] if Path(p).name!='tb_crc_cpu.sv']
    base=next(p for p in sources if p.name=='AXI2SD.v')
    original=base.read_text();parameter='parameter integer INIT_PRECLOCKS = 64000,'
    if original.count(parameter)!=1:raise RuntimeError('INIT parameter default anchor')
    (OUT/'AXI2SD_bound80.v').write_text(original.replace(parameter,'parameter integer INIT_PRECLOCKS = 80,'))
    sources=[OUT/'AXI2SD_bound80.v' if p==base else p for p in sources]
    sources.extend([OUT/'sd_file_card_model.sv',OUT/'tb_model_seek_observer_bound.sv'])
    (OUT/'verilator_sources_bound.f').write_text('\n'.join(wsl(p) for p in sources)+'\n')
    write(OUT/'VERILATOR_BOUND.json',{'status':'SIM_ONLY_EQUIVALENT_PARAMETER_BINDING_NOT_DUT_CHANGE',
        'reason':'Verilator5.020 does not support hierarchical defparam. Same effective INIT80 as ModelSim; only default changed in isolated copy.',
        'baseline_sha256':sha(base),'bound_sha256':sha(OUT/'AXI2SD_bound80.v'),
        'top_sha256':sha(OUT/'tb_model_seek_observer_bound.sv')})
    step('verilator_compile_bound',['wsl','-d','Ubuntu-A','--','verilator','--binary','--timing',
         '--public-flat-rw','-Wno-fatal','-j','4','--top-module','tb_model_seek',
         '-Mdir',VOBJ,'-o','sim','+incdir+'+wsl(SOC),'-f',wsl(OUT/'verilator_sources_bound.f')],budget=240)
    step('verilator_sim_hash',['wsl','-d','Ubuntu-A','--','sha256sum',VOBJ+'/sim'])


def archive():
    if OUT.name!='native_full_card_r5':
        raise RuntimeError('only the completed r5 card correction can qualify this suite')
    m=identity();cases={n:read(OUT/(n+'.json')) if (OUT/(n+'.json')).exists()
                       else read(OUT/('verilator_'+n+'.json')) for n in CASES}
    if any(r['status']!='PASS_CPU_NATIVE_SD_MODEL_FILE_WINDOW_NOT_FULL_DEPLOYMENT' for r in cases.values()):
        raise RuntimeError('incomplete qualification')
    for name, row in cases.items():
        if sha(OUT/(name+'.log'))!=row['log_sha256']:
            raise RuntimeError('case log changed '+name)
        if (OUT/name/'qualification.done').read_text().strip()!=CASES[name]:
            raise RuntimeError('missing independent completion '+name)
        if read(OUT/name/'metrics.json')!=row['metrics']:
            raise RuntimeError('case metrics changed '+name)
    comparison=None
    if (OUT/'verilator_nominal.json').exists():
        compared=read(OUT/'verilator_nominal.json')
        # Absolute scheduling can differ across engines. Compare the protocol
        # counts separately and retain both clocks; do not claim cycle equality.
        left=cases['nominal']['metrics'];right=compared['metrics']
        fields=['sd_dma_starts','sd_dma_done','written_words','cpu_crc_reads',
                'axi_aw','axi_b','axi_ar']
        if any(left[k]!=right[k] for k in fields):
            raise RuntimeError('cross-tool DDR transaction disagreement')
        comparison={'status':'PASS_DATA_AND_DDR_COUNTS_NOT_CYCLE_EQUIVALENCE',
                    'modelsim':left,'verilator':right,
                    'cycle_delta':right['cycles']-left['cycles']}
    EVIDENCE.mkdir(exist_ok=False)
    (EVIDENCE/'.gitattributes').write_text('* -text -whitespace\n')
    for p in OUT.iterdir():
        if p.suffix in ['.json','.log','.sv','.h','.map']:shutil.copy2(p,EVIDENCE/p.name)
    for name in CASES:
        for filename in ['metrics.json','qualification.done']:
            shutil.copy2(OUT/name/filename,EVIDENCE/(name+'_'+filename))
    for p in [REPO/'tools/run_c10_native_model_card.py',TEST/'fatfs_model_seek_main.c',
              REPO/'tests/tb_c10_model_seek_tail.sv']:
        shutil.copy2(p,EVIDENCE/p.name)
    traces={}
    for name in CASES:
        text=(OUT/(name+'.log')).read_text(errors='replace')
        traces[name]=[{'command':int(cmd),'argument':arg.lower()} for cmd,arg in
                      re.findall(r'SD_CARD_COMMAND time=\d+ CMD(\d+) arg=([0-9a-fA-F]+)',text)]
    write(EVIDENCE/'RESULT.json',{'status':'PASS_REAL_CPU_NATIVE_SD_FULL_MODEL_FILE_TWO_WINDOWS_WITH_NEGATIVES',
          'scope':m['scope'],'cases':cases,'sample_bytes':8192,'complete_file_bytes':m['card']['file_bytes'],
          'card':m['card'],'firmware':read(OUT/'FIRMWARE.json'),
          'full_model_ddr':'PENDING','freertos_sd':'PENDING','npu_of_this_firmware':'NOT_RUN','board':'PENDING',
          'input_sha256':m['sha256'],'evidence_sha256':{p.name:sha(p) for p in EVIDENCE.iterdir() if p.is_file()},
          'sd_command_traces':traces,'cross_tool_comparison':comparison,
          'verilator_nominal':read(OUT/'verilator_nominal.json') if (OUT/'verilator_nominal.json').exists() else None,
          'reproduce':'py -3 tools/run_c10_native_model_card.py <prepare|build|run|archive> --revision r5; run --case nominal/bresp/corrupt. All completed steps immutable; card image is reused from r1 with SHA verification.'})
    if OUT.name!='native_full_card_r1':
        for revision in ['r1','r2','r3','r4']:
            first=OUT.with_name('native_full_card_'+revision)
            for p in first.iterdir():
                if p.suffix in ['.json','.log','.sv','.h','.map','.f']:
                    shutil.copy2(p,EVIDENCE/(revision+'_failed_'+p.name))
        result=read(EVIDENCE/'RESULT.json')
        first_fw=read(OUT.with_name('native_full_card_r2')/'FIRMWARE.json')
        result['earlier_failures']={
            'r1':'Card model lacked CMD18; actual controller correctly requested multi-block transfer. No production change.',
            'r2':'Test monitor expected scalar+4 addresses at the32-byte-aligned physical DMA port. Production adapter line148 masks ffffffe0; corrected only monitor.',
            'r3':'CPU CRC correctly rejected the tail. ModelSim and read-only Verilator observer both failed; first differing byte7168 was already wrong at SD receiver, before W2 and DDR. Card CMD12 stopped the next gap but not the in-flight stale block.',
            'r3_observer_is_not_pass':True,
            'r4':'Generation cancellation prototype did not compile: missing newline produced enddat_out. vlog exit0 was insufficient; runner now rejects ** Error as well. No simulation qualification.',
            'r5':'Card-only generation token checked on each DAT edge cancels an old CMD18 transfer at CMD12. No production RTL, firmware, CRC or expected byte change.',
            'r2_to_r5_loaded_firmware_identical':all(sha(OUT/'firmware.bin')==sha(OUT.with_name('native_full_card_'+v)/'firmware.bin') for v in ['r2','r3','r4']),
            'r2_firmware':first_fw,
            'r2_build_cwd':'Initial build subprocess cwd was r1; all source/output/ini paths were absolute and pointed to r2. vlib visited the already-existing failed r1 cache; first-failure sources/logs/ELF preserved. Driver now resolves default cwd at call time.'}
        if not result['earlier_failures']['r2_to_r5_loaded_firmware_identical']:
            raise RuntimeError('firmware changed during monitor correction')
        result['evidence_sha256']={p.name:sha(p) for p in EVIDENCE.iterdir() if p.is_file() and p.name!='RESULT.json'}
        write(EVIDENCE/'RESULT.json',result)


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage',choices=['prepare','build','run','archive','compile_verilator','compile_verilator_bound','run_verilator'])
    p.add_argument('--case',choices=CASES,default='nominal')
    p.add_argument('--revision',choices=['r1','r2','r3','r4','r5'],default='r1');a=p.parse_args()
    OUT=OUT.with_name('native_full_card_'+a.revision)
    VOBJ='/tmp/c10-native-full-card-20261030-'+a.revision+'-observer-obj'
    {'prepare':prepare,'build':build,'run':lambda:execute(a.case),'archive':archive,
     'compile_verilator':compile_verilator,'compile_verilator_bound':compile_verilator_bound,
     'run_verilator':lambda:run_verilator(a.case)}[a.stage]()
