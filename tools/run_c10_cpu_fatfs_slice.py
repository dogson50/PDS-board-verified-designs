"""Real CPU/FatFs/native-SD segmented model slice; not full model or board."""
import argparse
import json
from pathlib import Path
import shutil
import struct
import subprocess
import time
import zlib

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl
from modelsim_result_gate import result_gate

EXP = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments')
BASE = EXP/'sd_cpu_payload_r1'
OUT = EXP/'deployment_r1/cpu_fatfs_slice_r1'
EVIDENCE = REPO/'evidence/C10_CPU_FATFS_SLICE_20261030'
SW = REPO/'designs/v0.6.0-d750-175-camera-touch-integration/software'
PACKAGE = REPO/'evidence/c10_firmware_build_20261029_r16/source/software'
FAT = PACKAGE/'fatfs_cn'
SOC = REPO/'designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc'
TEST = REPO/'tests/c10_sd_cpu'
OFFSET = 0x04020600
SLOTS = [0, 1, 257, 289, 291, 293]
MARKERS = {'nominal':'CPU_FATFS_SEGMENT_DDR_CRC_PASS',
           'bresp':'CPU_FATFS_SEGMENT_BRESP_REJECT_PASS',
           'zero_corrupt':'CPU_FATFS_SEGMENT_ZERO_CRC_REJECT_PASS'}


def step(name, command, budget):
    log = OUT/(name+'.log')
    if log.exists():raise RuntimeError('immutable result; diagnose before retry: '+name)
    start = time.monotonic()
    with log.open('wb') as stream:
        try:code = subprocess.run(list(map(str,command)),cwd=OUT,stdout=stream,
                                 stderr=subprocess.STDOUT,timeout=budget).returncode
        except subprocess.TimeoutExpired:code = None
    record = {'status':'PASS_PROCESS_ONLY' if code==0 else 'FAIL_TIMEOUT' if code is None else 'FAIL',
              'exit_code':code,'seconds':round(time.monotonic()-start,3),
              'command':list(map(str,command)),'log_sha256':sha(log)}
    write(OUT/(name+'.json'),record)
    print(json.dumps(record),flush=True)
    if code!=0:raise RuntimeError('failed '+name+'; preserve first failure')
    return record


def put16(p, off, value):struct.pack_into('<H',p,off,value)
def put32(p, off, value):struct.pack_into('<I',p,off,value)


def directory(p, off, name, attr, cluster, size=0):
    p[off:off+11]=name.encode('ascii');p[off+11]=attr
    put16(p,off+26,cluster);put32(p,off+28,size)


def prepare():
    OUT.mkdir(exist_ok=False)
    package = read(REPO/'evidence/C10_SEGMENTED_DEPLOYMENT_20261029/MANIFEST.json')
    dense = Path(package['source'])
    if sha(dense)!=package['source_sha256']:raise RuntimeError('model identity changed')
    relative = OFFSET-0x02800000
    with dense.open('rb') as stream:stream.seek(relative);data=stream.read(1536)
    if len(data)!=1536 or data[1024:]!=bytes(512) or not any(data[:1024]):
        raise RuntimeError('slice is not real1024 DATA +512 ZERO')
    extents = package['segments']
    if not any(s['kind']=='DATA' and s['offset']<=relative and
               s['offset']+s['bytes']==relative+1024 for s in extents):
        raise RuntimeError('not a verified static-weight DATA boundary')
    if not any(s['kind']=='ZERO' and s['offset']==relative+1024 and
               s['bytes']>=512 for s in extents):raise RuntimeError('ZERO extent identity')
    (OUT/'expected.bin').write_bytes(data)
    (OUT/'expected.memh').write_text(''.join('%02x\n'%v for v in data))
    crc=zlib.crc32(data)
    (OUT/'slice_config.h').write_text(
        '#define SLICE_OFFSET 0x%08xu\n#define SLICE_BYTES 1536u\n'
        '#define SLICE_DATA_BYTES 1024u\n#define SLICE_ZERO_BYTES 512u\n'
        '#define SLICE_CRC 0x%08xu\n'%(OFFSET,crc))
    # FAT16 superfloppy: one-sector clusters, file chain4 ->6, not contiguous.
    sectors={lba:bytearray(512) for lba in SLOTS}
    p=sectors[0];p[:3]=b'\xeb\x3c\x90';p[3:11]=b'C10SLICE'
    put16(p,11,512);p[13]=1;put16(p,14,1);p[16]=2;put16(p,17,512)
    put16(p,19,32768);p[21]=0xf8;put16(p,22,128)
    put16(p,24,32);put16(p,26,64);p[38]=0x29
    p[54:62]=b'FAT16   ';p[510:512]=b'\x55\xaa'
    for cluster,nxt in [(0,0xfff8),(1,0xffff),(2,0xffff),(4,6),(6,0xffff)]:
        put16(sectors[1],cluster*2,nxt)
    directory(sectors[257],0,'C10        ',0x10,2)
    directory(sectors[289],0,'.          ',0x10,2)
    directory(sectors[289],32,'..         ',0x10,0)
    directory(sectors[289],64,'MODEL   SEG',0x20,4,1024)
    sectors[291][:]=data[:512];sectors[293][:]=data[512:1024]
    card=BASE/'sd_payload_card_model.sv'
    text=card.read_text()
    old='reg[7:0]payload[0:511];initial $readmemh("feature_512_bytes.memh",payload);'
    new='reg[7:0]payload[0:3071];initial $readmemh("card_slots.memh",payload);'
    if text.count(old)!=1:raise RuntimeError('frozen native card changed')
    text=text.replace(old,new).replace('module sd_card_read_model(', 'module sd_fatfs_card_model(')
    text=text.replace('integer count;', 'integer count,slot;')
    anchor='count=switch_status?128:1024;'
    select='slot=0;\n   if(!switch_status)case(lba)\n'
    select+=''.join('    %d:slot=%d;\n'%(lba,i) for i,lba in enumerate(SLOTS))
    select+='    default:$fatal(1,"Unexpected FAT sector LBA=%0d",lba);\n   endcase\n   '
    text=text.replace(anchor,select+anchor)
    text=text.replace('value=payload[n/2]','value=payload[slot*512+n/2]')
    text=text.replace('if(arg!=32\'h123)$fatal(1,"Wrong raw LBA");','')
    (OUT/'sd_fatfs_card_model.sv').write_text(text)
    (OUT/'card_slots.memh').write_text(''.join('%02x\n'%v for lba in SLOTS for v in sectors[lba]))
    base=read(BASE/'RESULT.json')
    sources=[]
    for path,digest in base['rtl_inputs'].items():
        p=Path(path)
        if sha(p)!=digest:raise RuntimeError('qualified CPU/SD input changed: '+path)
        if p.name not in ['tb_sd_cpu.sv','sd_payload_card_model.sv']:sources.append(p)
    tb=(BASE/'tb_sd_cpu.sv').read_text().split(' reg[7:0]expected[0:511];')[0]
    tb=tb.replace('module tb_sd_cpu;', 'module tb_sd_fatfs;')
    tb=tb.replace('sd_card_read_model card(', 'sd_fatfs_card_model card(')
    tb+=(REPO/'tests/tb_c10_sd_fatfs_tail.sv').read_text()
    (OUT/'tb_sd_fatfs.sv').write_text(tb)
    sources.extend([OUT/'sd_fatfs_card_model.sv',OUT/'tb_sd_fatfs.sv'])
    sw=[TEST/'fatfs_start.S',TEST/'fatfs_main.c',SW/'c10_payload.c',
        FAT/'drivers/sdio.c',FAT/'fs/fatfs/ff.c',FAT/'fs/fatfs/diskio.c',FAT/'runtime/memory.c']
    headers=[TEST/'fatfs_link.ld',OUT/'slice_config.h',SW/'c10_payload.h',FAT/'fs/fatfs/ffconf.h',
             FAT/'fs/fatfs/ff.h',FAT/'fs/fatfs/diskio.h',FAT/'drivers/sdio.h',FAT/'include/soc.h',SOC/'soc_address_map.h']
    write(OUT/'PREPARED.json',{'status':'PREPARED_NOT_PASS','rtl_sha256':{str(p):sha(p) for p in sources},
        'software_sha256':{str(p):sha(p) for p in sw+headers},'software_sources':list(map(str,sw)),
        'runtime_sha256':{str(OUT/n):sha(OUT/n) for n in ['card_slots.memh','expected.memh']},
        'dense_source':str(dense),'dense_source_sha256':sha(dense),'slice_sha256':sha(OUT/'expected.bin'),
        'slice_crc32':'%08x'%crc,'logical_bytes':1536,'sd_data_bytes':1024,'cpu_zero_bytes':512,
        'addresses':{'cpu_uncached':hex(0x90000000+OFFSET),'shared_dma_axi':hex(0x10000000+OFFSET),
                     'c10_payload_offset':hex(OFFSET),'fixture_index':hex(OFFSET&0xfffff)},
        'fat_file_clusters':[4,6],'sd_slot_lbas':SLOTS,'frozen_base_sha256':sha(BASE/'RESULT.json'),
        'scope':'Baremetal CPU executes production ff.c/diskio/sdio/c10_payload through native SD pins and shared DMA/DDR model; actual static-weight slice, not FreeRTOS/full-model/NPU/board.',
        'budget':'One compile, <=240s/case and8M CPU/UI cycles; stop first unexpected failure. No formal RTL edits.',
        'fixture_scope':'1MiB DDR model low20-bit index with explicit slice address/range/guard checks; no assertion of full DDR capacity. SD INIT_PRECLOCKS80 simulation-only; all command/CRC/data semantics active.'})
    print('PREPARED_REAL_CPU_FATFS_MODEL_SLICE_NOT_PASS',flush=True)


def identity():
    manifest=read(OUT/'PREPARED.json')
    for field in ['rtl_sha256','software_sha256','runtime_sha256']:
        for path,digest in manifest[field].items():
            if sha(Path(path))!=digest:raise RuntimeError('changed input '+path)
    return manifest


def build():
    manifest=identity()
    flags=['-march=rv32im_zicsr','-mabi=ilp32','-mno-relax','-msmall-data-limit=0','-O2',
        '-ffreestanding','-fno-builtin','-ffunction-sections','-fdata-sections','-nostdlib','-nostartfiles',
        '-Wl,--gc-sections,--no-relax,-Map='+wsl(OUT/'firmware.map'),'-T',wsl(TEST/'fatfs_link.ld')]
    includes=[SW,OUT,SOC,FAT/'include',FAT/'drivers',FAT/'fs/fatfs']
    step('build',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc',*flags,
        *['-I'+wsl(p) for p in includes],'-I/usr/include/newlib',
        *[wsl(p) for p in manifest['software_sources']],'-lgcc','-o',wsl(OUT/'firmware.elf')],60)
    step('objcopy',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',
                   wsl(OUT/'firmware.elf'),wsl(OUT/'firmware.bin')],20)
    data=(OUT/'firmware.bin').read_bytes();data+=bytes(-len(data)%4)
    if len(data)>=0xb000:raise RuntimeError('firmware exceeds Boot stack reserve')
    (OUT/'boot.memh').write_text('@00000800\n'+''.join('%08x\n'%int.from_bytes(data[i:i+4],'little') for i in range(0,len(data),4)))
    write(OUT/'FIRMWARE.json',{'status':'BUILD_ONLY','bytes':len(data),'elf_sha256':sha(OUT/'firmware.elf'),
          'boot_sha256':sha(OUT/'boot.memh'),'linker_sha256':sha(TEST/'fatfs_link.ld')})


def compile_rtl():
    manifest=identity();bin_dir=Path('A:/modletech64_2020.4/win64')
    ini=OUT/'modelsim.ini';ini.write_text('[Library]\nwork = '+(OUT/'work').as_posix()+'\n')
    step('vlib',[bin_dir/'vlib.exe','work'],15)
    step('compile',[bin_dir/'vlog.exe','-sv','-modelsimini',ini,'-work','work','+incdir+'+str(SOC),
                    *manifest['rtl_sha256']],120)


def execute(case):
    identity();fw=read(OUT/'FIRMWARE.json')
    if fw['boot_sha256']!=sha(OUT/'boot.memh'):raise RuntimeError('firmware changed')
    if read(OUT/'compile.json')['exit_code']!=0:raise RuntimeError('compile did not pass')
    done=OUT/'qualification.done'
    if done.exists():done.unlink()
    flags={'nominal':[],'bresp':['+inject_bresp'],'zero_corrupt':['+corrupt_zero']}[case]
    record=step(case,[Path('A:/modletech64_2020.4/win64/vsim.exe'),'-batch','-modelsimini',OUT/'modelsim.ini',
         '-onfinish','stop','work.tb_sd_fatfs',*flags,'-do',result_gate(MARKERS[case],done)],240)
    text=(OUT/(case+'.log')).read_text(errors='replace')
    passed=MARKERS[case] in text and '** Fatal' not in text and done.read_text().strip()==MARKERS[case]
    record.update(status='PASS_CPU_NATIVE_SD_FATFS_SEGMENT_SLICE' if passed else 'FAIL_QUALIFICATION',
                  metrics=read(OUT/'metrics.json'),marker=MARKERS[case])
    write(OUT/(case+'.json'),record)
    if not passed:raise RuntimeError('result/marker mismatch')


def archive():
    manifest=identity();cases={name:read(OUT/(name+'.json')) for name in MARKERS}
    if not all(c['status']=='PASS_CPU_NATIVE_SD_FATFS_SEGMENT_SLICE' for c in cases.values()):
        raise RuntimeError('case qualification incomplete')
    EVIDENCE.mkdir(exist_ok=True)
    names=['PREPARED.json','FIRMWARE.json','firmware.map','slice_config.h','expected.bin',
           'expected.memh','card_slots.memh','sd_fatfs_card_model.sv','tb_sd_fatfs.sv']
    names += [name+suffix for name in ['build','objcopy','vlib','compile',*MARKERS] for suffix in ['.json','.log']]
    for name in names:shutil.copy2(OUT/name,EVIDENCE/name)
    first=EXP/'deployment_r1/cpu_fatfs_slice_r1'
    if OUT!=first:
        for name in ['PREPARED.json','FIRMWARE.json','nominal.json','nominal.log','tb_sd_fatfs.sv']:
            shutil.copy2(first/name,EVIDENCE/('r1_failed_'+name))
        correction={'status':'MONITOR_ACCOUNTING_CORRECTED_NO_DUT_OR_FIRMWARE_EDIT',
            'first_failure':'Final monitor summed padded DMA filesize words and compared with128 effective ZERO stores.',
            'protocol_source':'axi32_dma_axis_adapter.v pads each scalar CPU store to8 stream words, with only1 WSTRB=f.',
            'r1_firmware':read(first/'FIRMWARE.json'),'r2_firmware':read(OUT/'FIRMWARE.json'),
            'same_firmware_elf':sha(first/'firmware.elf')==sha(OUT/'firmware.elf'),
            'same_loaded_binary':sha(first/'firmware.bin')==sha(OUT/'firmware.bin'),
            'same_boot_memh':sha(first/'boot.memh')==sha(OUT/'boot.memh'),
            'elf_identity_scope':'ELF container hashes differ; actual loaded raw binary and Boot image must match exactly. Both ELF hashes retained; no ELF byte-identity claim.',
            'r2_nominal_observed':cases['nominal']['metrics'],
            'checks':'128 accepted strobe-enabled zero words,128 CPU commands,1024 padded stream words; full DDR bytes/CRC/guards and original AXI assertions retained.'}
        if not correction['same_loaded_binary'] or not correction['same_boot_memh']:
            raise RuntimeError('firmware unexpectedly changed during monitor correction')
        write(EVIDENCE/'MONITOR_CORRECTION.json',correction)
    record={'status':'PASS_CPU_FATFS_NATIVE_SD_DDR_MODEL_SLICE_WITH_NEGATIVES',
        'scope':manifest['scope'],'logical_bytes':1536,'sd_data_bytes':1024,'cpu_zero_bytes':512,
        'crc32':manifest['slice_crc32'],'slice_sha256':manifest['slice_sha256'],'cases':cases,
        'firmware':read(OUT/'FIRMWARE.json'),'full_model':'PENDING','board':'PENDING',
        'address_contract':{'c10_payload_offset':hex(OFFSET),'cpu_uncached':hex(0x90000000+OFFSET),
                            'shared_dma_and_ddr_controller_address':hex(0x10000000+OFFSET),
                            'fixture_low20_index':hex(OFFSET&0xfffff)},
        'prepared_address_label_correction':'Original PREPARED model_ddr_local field actually means C10 payload offset. It is NOT the DDR-controller address. Original manifest and SHA preserved; addresses used by RTL/tests were correct.',
        'reproduce':'Recorded command arrays in each step JSON; stage prepare, build, compile, run --case nominal/bresp/zero_corrupt, archive with the same --revision. Completed directory immutable; use a new isolated directory for deliberate reproduction.',
        'evidence_sha256':{str(EVIDENCE/n):sha(EVIDENCE/n) for n in names}}
    write(EVIDENCE/'RESULT.json',record);write(OUT/'RESULT.json',record)
    print(record['status'],flush=True)


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('stage',choices=['prepare','build','compile','run','archive'])
    ap.add_argument('--case',choices=MARKERS,default='nominal')
    ap.add_argument('--revision',choices=['r1','r2'],default='r1')
    args=ap.parse_args()
    OUT=EXP/('deployment_r1/cpu_fatfs_slice_'+args.revision)
    {'prepare':prepare,'build':build,'compile':compile_rtl,'run':lambda:execute(args.case),'archive':archive}[args.stage]()
