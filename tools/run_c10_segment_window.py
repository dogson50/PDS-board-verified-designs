"""Real CPU/native SD expands a compact window at its original DDR addresses."""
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
from modelsim_result_gate import result_gate

EXP = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/deployment_r1')
OUT = EXP/'segment_window_r1'
CPU = EXP/'payload_crc_r1'
NATIVE = REPO/'evidence/C10_NATIVE_MODEL_CARD_20261030'
EVIDENCE = REPO/'evidence/C10_SEGMENT_WINDOW_20261030'
SW = REPO/'designs/v0.6.0-d750-175-camera-touch-integration/software'
SOC = SW.parent/'project/snapshot/source/soc'
FAT = REPO/'evidence/c10_firmware_build_20261029_r16/source/software/fatfs_cn'
TEST = REPO/'tests/c10_sd_cpu'
BIN = Path('A:/modletech64_2020.4/win64')
CASES = {'nominal':'CPU_SD_SEGMENT_WINDOW_PASS',
         'bresp':'CPU_SD_SEGMENT_WINDOW_BRESP_REJECT_PASS',
         'zero_corrupt':'CPU_SD_SEGMENT_WINDOW_ZERO_CRC_REJECT_PASS'}


def step(name, command, markers=(), budget=120, cwd=OUT):
    log = OUT/(name+'.log')
    if log.exists():raise RuntimeError('immutable experiment '+name)
    start=time.monotonic()
    with log.open('wb') as stream:
        try:code=subprocess.run(list(map(str,command)),cwd=cwd,stdout=stream,
                                stderr=subprocess.STDOUT,timeout=budget).returncode
        except subprocess.TimeoutExpired:code=None
    text=log.read_text(errors='replace')
    good=code==0 and all(s in text for s in markers) and '** Error' not in text and '** Fatal' not in text
    row={'status':'PASS_PROCESS_AND_MARKERS' if good else 'FAIL','exit_code':code,
         'seconds':round(time.monotonic()-start,3),'command':list(map(str,command)),
         'cwd':str(cwd),'log_sha256':sha(log),'markers':list(markers)}
    write(OUT/(name+'.json'),row);print(json.dumps(row),flush=True)
    if not good:raise RuntimeError('first failure '+name+'\n'+text[-1800:])
    return row


def prepare():
    OUT.mkdir(exist_ok=True)
    if set(p.name for p in OUT.iterdir())-{'unit'}:raise RuntimeError('preserve existing stage')
    model=read(REPO/'evidence/C10_SEGMENTED_DEPLOYMENT_20261029/MANIFEST.json')
    dense=Path(model['source']);compact=EXP/'segmented_r2/C10/MODEL.SEG'
    card=read(NATIVE/'RESULT.json')['card']
    for p,digest in [(dense,model['source_sha256']),(compact,model['compact_sha256']),
                     (Path(card['path']),card['sha256'])]:
        if sha(p)!=digest:raise RuntimeError('payload identity '+str(p))
    expected_spans=[{'kind':'DATA','bytes':512},{'kind':'ZERO','bytes':130560},
                    {'kind':'DATA','bytes':2560}]
    if any(s['kind']!=e['kind'] or s['bytes']!=e['bytes'] for s,e in zip(model['segments'][2:5],expected_spans)):
        raise RuntimeError('formal segment sequence changed')
    with dense.open('rb') as stream:stream.seek(0x01800000);data=stream.read(133632)
    with compact.open('rb') as stream:stream.seek(2764800);packed=stream.read(3072)
    if data!=packed[:512]+bytes(130560)+packed[512:] or len(data)!=133632:
        raise RuntimeError('original-address reconstruction mismatch')
    (OUT/'expected.bin').write_bytes(data)
    (OUT/'expected.memh').write_text(''.join('%02x\n'%v for v in data))
    (OUT/'segment_window_config.h').write_text(
        '#define MODEL_FILE_BYTES 18342912u\n#define WINDOW_FILE_OFFSET 2764800u\n'
        '#define WINDOW_LOGICAL_BYTES 133632u\n#define WINDOW_LOGICAL_CRC UINT32_C(0x%08x)\n'%zlib.crc32(data))
    prefix=(EXP/'native_full_card_r5/tb_model_seek.sv').read_text().split(' wire[31:0]card_commands,card_sectors;')[0]
    if prefix.count('module tb_model_seek;')!=1:raise RuntimeError('qualified CPU template changed')
    (OUT/'tb_segment_window.sv').write_text(prefix.replace('module tb_model_seek;','module tb_segment_window;')+
                                      (REPO/'tests/tb_c10_segment_window_tail.sv').read_text())
    shutil.copy2(NATIVE/'sd_file_card_model.sv',OUT/'sd_file_card_model.sv')
    frozen=read(CPU/'PREPARED.json')
    rtl=[Path(p) for p in frozen['rtl_sources'] if Path(p).name!='tb_crc_cpu.sv']
    for p in rtl:
        if sha(p)!=frozen['sha256'][str(p)]:raise RuntimeError('cached RTL source changed '+str(p))
    sources=rtl+[SW/'c10_payload.c',SW/'c10_payload.h',SOC/'soc_address_map.h',
        TEST/'segment_window_main.c',TEST/'fatfs_start.S',TEST/'fatfs_link.ld',
        REPO/'tests/tb_c10_segment_window_tail.sv',OUT/'tb_segment_window.sv',
        OUT/'sd_file_card_model.sv',OUT/'segment_window_config.h',OUT/'expected.memh',
        OUT/'expected.bin',FAT/'fs/fatfs/ff.h',FAT/'fs/fatfs/ff.c',FAT/'fs/fatfs/ffconf.h',
        FAT/'fs/fatfs/diskio.c',FAT/'drivers/sdio.c',FAT/'drivers/sdio.h',
        FAT/'include/soc.h',FAT/'runtime/memory.c',CPU/'compile.json',CPU/'PREPARED.json']
    write(OUT/'PREPARED.json',{'status':'PREPARED_NOT_PASS','git_head':subprocess.check_output(
        ['git','rev-parse','HEAD'],cwd=REPO,text=True).strip(),'input_sha256':{str(p):sha(p) for p in sources},
        'dense_source':str(dense),'dense_sha256':sha(dense),'card':card,
        'logical_bytes':133632,'data_bytes':3072,'zero_bytes':130560,'crc32':'%08x'%zlib.crc32(data),
        'cpu_alias':'0x94000000','c10_offset':'0x04000000','shared_dma_axi':'0x14000000',
        'scope':'RTL_DDR_MODEL baremetal CPU125, production c10_payload/ff/diskio/sdio, native SD pins and shared DMA. Actual original weight addresses and full ZERO gap; no relocation. Not full model, FreeRTOS, NPU or BOARD.',
        'fixture_scope':'Existing1MiB low20-bit DDR fixture; all full32-bit requests bounded to0x14000000..0x140209ff and checked, no full-DDR-capacity claim.',
        'budget':'Reuse compiled CPU/DDR library; one tiny top/card compile. Each case <=1050s/35M CPU cycles; stop first unexpected failure. No PDS.'})


def identity():
    m=read(OUT/'PREPARED.json')
    for p,digest in m['input_sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('input changed '+p)
    if sha(Path(m['card']['path']))!=m['card']['sha256']:raise RuntimeError('card changed')
    return m


def build():
    identity()
    flags=['-march=rv32im_zicsr','-mabi=ilp32','-mno-relax','-msmall-data-limit=0','-O2',
           '-ffreestanding','-fno-builtin','-ffunction-sections','-fdata-sections']
    includes=['-I'+wsl(p) for p in [SW,OUT,SOC,FAT/'include',FAT/'drivers',FAT/'fs/fatfs']]
    step('build',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc',*flags,*includes,
        '-I/usr/include/newlib','-nostdlib','-nostartfiles','-Wl,--gc-sections,--no-relax,-Map='+wsl(OUT/'firmware.map'),
        '-T',wsl(TEST/'fatfs_link.ld'),wsl(TEST/'fatfs_start.S'),wsl(TEST/'segment_window_main.c'),
        wsl(SW/'c10_payload.c'),*[wsl(FAT/p) for p in ['drivers/sdio.c','fs/fatfs/ff.c',
          'fs/fatfs/diskio.c','runtime/memory.c']],'-lgcc','-o',wsl(OUT/'firmware.elf')])
    step('objcopy',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',
                   wsl(OUT/'firmware.elf'),wsl(OUT/'firmware.bin')])
    data=(OUT/'firmware.bin').read_bytes();data+=bytes(-len(data)%4)
    if len(data)>=0xb000:raise RuntimeError('Boot image/stack overlap')
    (OUT/'boot.memh').write_text('@00000800\n'+''.join('%08x\n'%int.from_bytes(data[i:i+4],'little') for i in range(0,len(data),4)))
    write(OUT/'FIRMWARE.json',{'status':'BUILD_ONLY','bytes':len(data),
        'sha256':{str(OUT/n):sha(OUT/n) for n in ['firmware.elf','firmware.bin','firmware.map','boot.memh']}})
    ini=OUT/'modelsim.ini';ini.write_text('[Library]\nwork = '+(OUT/'work').as_posix()+'\nfrozen = '+(CPU/'work').as_posix()+'\n')
    step('vlib',[BIN/'vlib.exe','work'])
    step('compile',[BIN/'vlog.exe','-sv','-modelsimini',ini,'-work','work','+incdir+'+str(SOC),
                    OUT/'sd_file_card_model.sv',OUT/'tb_segment_window.sv'])


def execute(case):
    m=identity()
    for p,digest in read(OUT/'FIRMWARE.json')['sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('firmware changed')
    cwd=OUT/case;cwd.mkdir(exist_ok=False)
    for name in ['boot.memh','expected.memh']:shutil.copy2(OUT/name,cwd/name)
    flags={'nominal':[],'bresp':['+inject_bresp'],'zero_corrupt':['+corrupt_zero']}[case]
    row=step(case,[BIN/'vsim.exe','-batch','-modelsimini',OUT/'modelsim.ini','-L','frozen',
        '-onfinish','stop','work.tb_segment_window','+SD_IMAGE='+Path(m['card']['path']).as_posix(),
        *flags,'-do',result_gate(CASES[case],cwd/'qualification.done')],markers=[CASES[case]],budget=1050,cwd=cwd)
    if (cwd/'qualification.done').read_text().strip()!=CASES[case]:raise RuntimeError('missing qualification')
    row.update(status='PASS_CPU_SD_ORIGINAL_ADDRESS_SEGMENT_WINDOW',metrics=read(cwd/'metrics.json'))
    write(OUT/(case+'.json'),row)


def host():
    m=identity()
    sources=[SW/'c10_payload.c',FAT/'fs/fatfs/ff.c',FAT/'fs/fatfs/diskio.c',
             REPO/'tests/c10_payload_host/test_fatfs_segments.c']
    step('host_build',['wsl','-d','Ubuntu-A','--','gcc','-std=c11','-O2','-Wall','-Wextra','-Werror',
        '-DC10_PAYLOAD_HOST_TEST','-DC10_PAYLOAD_WINDOW_TEST',
        *['-I'+wsl(p) for p in [SW,SOC,FAT/'fs/fatfs',FAT/'drivers',FAT/'include']],
        *map(wsl,sources),'-o',wsl(OUT/'fatfs_windows')])
    step('host_windows',['wsl','-d','Ubuntu-A','--',wsl(OUT/'fatfs_windows'),
        wsl(EXP/'segmented_r2/C10/MODEL.SEG'),wsl(Path(m['dense_source']))],
        markers=['mode=nominal result=0 expected=0','mode=data_corruption result=-6 expected=-6',
                 'mode=zero_hole_corruption result=-6 expected=-6',
                 'WINDOW_STATIC_WEIGHTS result=0 crc=bf804191 untouched_camera_scratch=PASS',
                 'WINDOW_LIFECYCLE_DDR_BYTES=72378368 expected=72378368',
                 'C10_SEGMENT_WINDOW_REAL_FATFS_HOST=PASS NOT_RTL_NOT_BOARD',
                 'C10_SEGMENT_REAL_FATFS_HOST=PASS NOT_RTL_NOT_BOARD'])
    write(OUT/'HOST_INPUTS.json',{'scope':'REAL_FATFS_HOST_NOT_CPU_SD_RTL',
        'source_sha256':{str(p):sha(p) for p in sources+[SW/'c10_payload.h',SW/'c10_model_segments.h']},
        'binary_sha256':sha(OUT/'fatfs_windows')})
    step('freertos_build',['wsl','-d','Ubuntu-A','--','env','C10_RUN_MODE=INFERENCE_RUN',
        'C10_SIM_ONLY_PRELOADED=0','C10_FIRMWARE_OUT='+wsl(OUT/'freertos'),
        'bash',wsl(REPO/'tests/c10_payload_host/build_firmware_wsl.sh')],
        markers=['BUILD_PASS_NOT_BOARD_TESTED'],budget=180)


def archive():
    m=identity();cases={n:read(OUT/(n+'.json')) for n in CASES}
    if any(v['status']!='PASS_CPU_SD_ORIGINAL_ADDRESS_SEGMENT_WINDOW' for v in cases.values()):
        raise RuntimeError('incomplete suite')
    for name,row in cases.items():
        if (row['exit_code']!=0 or sha(OUT/(name+'.log'))!=row['log_sha256'] or
            (OUT/name/'qualification.done').read_text().strip()!=CASES[name] or
            read(OUT/name/'metrics.json')!=row['metrics']):
            raise RuntimeError('case evidence mismatch '+name)
        q=row['metrics']
        expected=(1,1,128,0,0,0,1,1,0) if name=='bresp' else (2,2,768,32640,32640,33408,32646,32646,33408)
        actual=tuple(q[k] for k in ['sd_starts','sd_done','sd_words','zero_words','zero_done',
                                   'crc_reads','axi_aw','axi_b','axi_ar'])
        if actual!=expected:raise RuntimeError('case transaction coverage '+name)
    for name in ['host_build','host_windows','freertos_build']:
        row=read(OUT/(name+'.json'))
        text=(OUT/(name+'.log')).read_text(errors='replace')
        if (row['status']!='PASS_PROCESS_AND_MARKERS' or row['exit_code']!=0 or
            sha(OUT/(name+'.log'))!=row['log_sha256'] or
            any(marker not in text for marker in row['markers'])):
            raise RuntimeError('host/build gate '+name)
    for p,digest in read(OUT/'HOST_INPUTS.json')['source_sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('host source changed '+p)
    if sha(OUT/'fatfs_windows')!=read(OUT/'HOST_INPUTS.json')['binary_sha256']:
        raise RuntimeError('host executable changed')
    unit=(OUT/'unit/run.log').read_text()
    unit_cases=re.findall(r'^PAYLOAD_TEST_(\w+)=PASS$',unit,re.M)
    if (len(set(unit_cases))!=32 or 'C10_PAYLOAD_HOST_RESULT=PASS' not in unit or
        read(OUT/'unit/RESULT.json')['status']!='PASS'):
        raise RuntimeError('unit suite incomplete')
    for line in (OUT/'unit/SHA256SUMS').read_text().splitlines():
        digest,path=line.split(None,1)
        local=windows(path.strip())
        if sha(local)!=digest:raise RuntimeError('unit input/output identity '+path)
    firmware=read(OUT/'freertos/C10_FIRMWARE_BUILD_RESULT.json')
    if firmware['status']!='BUILD_PASS_NOT_BOARD_TESTED' or firmware['sim_only_preloaded']:
        raise RuntimeError('firmware qualification')
    for key in ['elf','app_bin','bundle']:
        item=firmware[key];local=windows(item['path'])
        if local.stat().st_size!=item['bytes'] or sha(local)!=item['sha256']:
            raise RuntimeError('firmware artifact identity '+key)
    mapping=(OUT/'freertos/freertos_demo.map').read_text()
    def address(symbol):
        return int(re.findall(r'^\s*(0x[0-9a-f]+)\s+'+symbol+r'(?:\s|$)',mapping,re.M)[-1],16)
    end,workspace,stack=[address(s) for s in ['__image_end','__ddr_bss_end','__stack_limit']]
    if not 0x84300000<end<=0x84340000 or not 0x84200000<workspace<stack==0x8420f000:
        raise RuntimeError('firmware link layout')
    EVIDENCE.mkdir(exist_ok=False);(EVIDENCE/'.gitattributes').write_text('* -text -whitespace\n')
    for p in OUT.iterdir():
        if p.suffix in ['.json','.log','.h','.sv','.map']:shutil.copy2(p,EVIDENCE/p.name)
    for case in CASES:
        for name in ['metrics.json','qualification.done']:shutil.copy2(OUT/case/name,EVIDENCE/(case+'_'+name))
    for p in [TEST/'segment_window_main.c',SW/'c10_payload.c',SW/'c10_payload.h']:
        shutil.copy2(p,EVIDENCE/p.name)
    for name in ['RESULT.json','run.log','SHA256SUMS']:
        shutil.copy2(OUT/'unit'/name,EVIDENCE/('unit_'+name))
    for name in ['C10_FIRMWARE_BUILD_RESULT.json','freertos_demo.map']:
        shutil.copy2(OUT/'freertos'/name,EVIDENCE/('freertos_'+name))
    for p in [REPO/'tests/c10_payload_host/test_fatfs_segments.c',
              REPO/'tests/c10_payload_host/test_payload_loader.c',
              REPO/'tools/run_c10_segment_window.py']:
        shutil.copy2(p,EVIDENCE/p.name)
    write(EVIDENCE/'RESULT.json',{'status':'PASS_CPU_SD_ORIGINAL_ADDRESS_DATA_ZERO_WINDOW_WITH_NEGATIVES',
        'scope':m['scope'],'cases':cases,'input_sha256':m['input_sha256'],
        'logical_bytes':133632,'sd_data_bytes':3072,'actual_zero_bytes':130560,
        'cpu_words_read':33408,'crc32':m['crc32'],'full_model_ddr':'PENDING',
        'full_host_lifecycle':'PASS_STATIC_CAMERA_SCRATCH_BYTE_EXACT_72378368',
        'unit_cases_from_log':unit_cases,'unit_count':len(unit_cases),
        'unit_metadata_note':'Original run.sh lists24 old cases; all32 actual PASS markers and SHA verified without rerunning.',
        'linked_app_end':hex(end),'app_free_bytes':0x84340000-end,
        'workspace_end':hex(workspace),'stack_limit':hex(stack),
        'freertos_build':firmware,
        'freertos_sd':'PENDING','npu_of_this_firmware':'NOT_RUN','board':'PENDING',
        'evidence_sha256':{p.name:sha(p) for p in EVIDENCE.iterdir() if p.is_file()},
        'reproduce':'py -3 tools/run_c10_segment_window.py prepare/build/run --case nominal,bresp,zero_corrupt/archive; existing stages immutable.'})


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage',choices=['prepare','build','run','host','archive'])
    p.add_argument('--case',choices=CASES,default='nominal');a=p.parse_args()
    {'prepare':prepare,'build':build,'run':lambda:execute(a.case),'host':host,'archive':archive}[a.stage]()
