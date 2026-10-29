"""Measure the exact loader CRC on real CPU/DDR RTL; no SD/Full74 claim."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import time
import zlib

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl
from modelsim_result_gate import result_gate

EXP = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments')
OUT = EXP/'deployment_r1/payload_crc_r1'
BASE = EXP/'sd_cpu_payload_r1'
SW = REPO/'designs/v0.6.0-d750-175-camera-touch-integration/software'
SOC = SW.parent/'project/snapshot/source/soc'
TEST = REPO/'tests/c10_sd_cpu'
HOST = REPO/'tests/c10_payload_host'
FAT = REPO/'evidence/c10_firmware_build_20261029_r16/source/software/fatfs_cn'
EVIDENCE = REPO/'evidence/C10_PAYLOAD_CRC_20261030'
BIN = Path('A:/modletech64_2020.4/win64')
BASE_COMMIT = 'ec69cb08b04fc5c4aba7d82af6c954ab0ff92e93'


def step(name, command, markers=(), budget=180, cwd=OUT):
    log = OUT/(name+'.log')
    if log.exists():
        raise RuntimeError('preserve existing result: '+name)
    start = time.monotonic()
    with log.open('wb') as stream:
        try:
            code = subprocess.run(list(map(str, command)), cwd=cwd, stdout=stream,
                                  stderr=subprocess.STDOUT, timeout=budget).returncode
        except subprocess.TimeoutExpired:
            code = None
    text = log.read_text(errors='replace')
    passed = code == 0 and all(m in text for m in markers)
    record = {'status': 'PASS_PROCESS_AND_MARKERS' if passed else 'FAIL',
              'exit_code': code, 'seconds': round(time.monotonic()-start, 3),
              'command': list(map(str, command)), 'cwd': str(cwd),
              'log_sha256': sha(log), 'required_markers': list(markers)}
    write(OUT/(name+'.json'), record)
    print(json.dumps(record), flush=True)
    if not passed:
        raise RuntimeError('first failure retained: '+name+'\n'+text[-1800:])
    return record


def prepare():
    OUT.mkdir(exist_ok=False)
    source = SW/'c10_payload.c'
    baseline = subprocess.check_output(['git', 'show', BASE_COMMIT+':'+source.relative_to(REPO).as_posix()], cwd=REPO)
    (OUT/'baseline.c').write_bytes(baseline)
    shutil.copy2(source, OUT/'candidate.c')
    manifest = read(REPO/'evidence/C10_SEGMENTED_DEPLOYMENT_20261029/MANIFEST.json')
    dense = Path(manifest['source'])
    if sha(dense) != manifest['source_sha256']:
        raise RuntimeError('dense model hash mismatch')
    with dense.open('rb') as stream:
        stream.seek(0x04020600-0x02800000)
        data = stream.read(4096)
    if len(data) != 4096 or not any(data):
        raise RuntimeError('real weight sample missing')
    (OUT/'expected.bin').write_bytes(data)
    (OUT/'expected.memh').write_text(''.join('%02x\n'%v for v in data))
    (OUT/'crc_config.h').write_text('#define CRC_EXPECTED UINT32_C(0x%08x)\n'%zlib.crc32(data))
    frozen = read(BASE/'RESULT.json')['rtl_inputs']
    sources = []
    for path, digest in frozen.items():
        p = Path(path)
        if sha(p) != digest:
            raise RuntimeError('qualified RTL input changed: '+path)
        if p.name not in ['tb_sd_cpu.sv', 'sd_payload_card_model.sv']:
            sources.append(p)
    prefix = (BASE/'tb_sd_cpu.sv').read_text().split(' wire[31:0]card_commands,card_sectors;')[0]
    if 'module tb_sd_cpu;' not in prefix:
        raise RuntimeError('template anchor changed')
    (OUT/'tb_crc_cpu.sv').write_text(prefix.replace('module tb_sd_cpu;', 'module tb_crc_cpu;')+
                                  (REPO/'tests/tb_c10_crc32_tail.sv').read_text())
    sources.append(OUT/'tb_crc_cpu.sv')
    inputs = [source, SW/'c10_payload.h', SOC/'soc_address_map.h', HOST/'test_crc32_readback.c',
              TEST/'crc32_main.c', TEST/'fatfs_start.S', TEST/'fatfs_link.ld',
              REPO/'tests/tb_c10_crc32_tail.sv', OUT/'baseline.c', OUT/'candidate.c',
              OUT/'crc_config.h', OUT/'expected.bin', OUT/'expected.memh'] + sources
    write(OUT/'PREPARED.json', {'status': 'PREPARED_NOT_PASS', 'baseline_commit': BASE_COMMIT,
          'git_head': subprocess.check_output(['git','rev-parse','HEAD'],cwd=REPO,text=True).strip(),
          'sha256': {str(p):sha(p) for p in inputs}, 'rtl_sources': list(map(str,sources)),
          'weight_model': str(dense), 'weight_model_sha256': sha(dense),
          'weight_crc32': '%08x'%zlib.crc32(data), 'bytes':4096,
          'cpu_uncached': '0x94020600', 'ddr_axi': '0x14020600',
          'scope': 'SIM_ONLY physical DDR preload; real CPU instructions/cache/AXI/shared DMA readback cost, not SD loading or NPU computation.',
          'budget': 'One RTL compile; baseline/candidate/corrupt each <=180s and6M cycles; stop first unexpected failure. No PDS.'})


def identity():
    m = read(OUT/'PREPARED.json')
    for p, digest in m['sha256'].items():
        if sha(Path(p)) != digest:
            raise RuntimeError('tested input changed: '+p)
    return m


def build():
    identity()
    cc = ['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc']
    common = ['-march=rv32im_zicsr','-mabi=ilp32','-mno-relax','-msmall-data-limit=0',
              '-O2','-ffreestanding','-fno-builtin','-ffunction-sections','-fdata-sections']
    step('start', cc+common+['-c',wsl(TEST/'fatfs_start.S'),'-o',wsl(OUT/'start.o')])
    for name in ['baseline','candidate']:
        directory = OUT/name
        directory.mkdir()
        includes = ['-I'+wsl(p) for p in [OUT, SW, SOC, HOST/'include']]
        step('build_'+name, cc+common+includes+['-nostdlib','-nostartfiles',
             '-Wl,--gc-sections,--no-relax,-Map='+wsl(directory/'firmware.map'),
             '-T',wsl(TEST/'fatfs_link.ld'),'-include',wsl(OUT/(name+'.c')),
             wsl(TEST/'crc32_main.c'),wsl(OUT/'start.o'),'-lgcc','-o',wsl(directory/'firmware.elf')])
        step('objcopy_'+name, ['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy',
             '-O','binary',wsl(directory/'firmware.elf'),wsl(directory/'firmware.bin')])
        data = (directory/'firmware.bin').read_bytes()
        data += bytes(-len(data)%4)
        if len(data) >= 0xb000:
            raise RuntimeError('Boot SRAM stack reserve exceeded')
        (directory/'boot.memh').write_text('@00000800\n'+''.join('%08x\n'%int.from_bytes(data[i:i+4],'little')
                                                              for i in range(0,len(data),4)))
        shutil.copy2(OUT/'expected.memh',directory/'expected.memh')
        write(directory/'FIRMWARE.json',{'bytes':len(data),'sha256':{str(p):sha(p) for p in directory.iterdir() if p.is_file()}})
    ini = OUT/'modelsim.ini'
    ini.write_text('[Library]\nwork = '+(OUT/'work').as_posix()+'\n')
    step('vlib',[BIN/'vlib.exe','work'])
    step('compile',[BIN/'vlog.exe','-sv','-modelsimini',ini,'-work','work',
                    '+incdir+'+str(SOC),*identity()['rtl_sources']])


def host():
    identity()
    for name in ['baseline','candidate']:
        step('oracle_compile_'+name,['wsl','-d','Ubuntu-A','--','gcc','-std=c11','-O2',
             '-Wall','-Wextra','-Werror','-D_GNU_SOURCE','-DC10_PAYLOAD_HOST_TEST',
             '-ffunction-sections','-fdata-sections','-Wl,--gc-sections',
             *['-I'+wsl(p) for p in [SW,SOC,HOST/'include']],
             '-include',wsl(OUT/(name+'.c')),wsl(HOST/'test_crc32_readback.c'),
             '-o',wsl(OUT/('oracle_'+name))])
        step('oracle_'+name,['wsl','-d','Ubuntu-A','--',wsl(OUT/('oracle_'+name))],
             ['CRC32_READBACK_ORACLE_GUARD_PASS'])
    step('unit',['wsl','-d','Ubuntu-A','--','env','C10_PAYLOAD_TEST_OUT='+wsl(OUT/'unit'),
                 'bash',wsl(HOST/'run.sh')],['PAYLOAD_TEST_SEGMENT_COUNT_REJECT=PASS','C10_PAYLOAD_HOST_RESULT=PASS'])
    includes = [SW,SOC,FAT/'fs/fatfs',FAT/'drivers',FAT/'include']
    step('fatfs_compile',['wsl','-d','Ubuntu-A','--','gcc','-std=c11','-O2','-Wall','-Wextra','-Werror',
         '-DC10_PAYLOAD_HOST_TEST',*['-I'+wsl(p) for p in includes],wsl(SW/'c10_payload.c'),
         wsl(FAT/'fs/fatfs/ff.c'),wsl(FAT/'fs/fatfs/diskio.c'),wsl(HOST/'test_fatfs_segments.c'),
         '-o',wsl(OUT/'fatfs_test')])
    step('full_fatfs',['wsl','-d','Ubuntu-A','--',wsl(OUT/'fatfs_test'),
         wsl(EXP/'deployment_r1/segmented_r2/C10/MODEL.SEG'),wsl(Path(identity()['weight_model']))],
         ['mode=nominal result=0 expected=0','mode=data_corruption result=-6 expected=-6',
          'mode=zero_hole_corruption result=-6 expected=-6','FATFS_FULL_DDR_BYTES=72378368 expected=72378368',
          'C10_SEGMENT_REAL_FATFS_HOST=PASS NOT_RTL_NOT_BOARD'])
    step('freertos_build',['wsl','-d','Ubuntu-A','--','env','C10_RUN_MODE=INFERENCE_RUN',
         'C10_SIM_ONLY_PRELOADED=0','C10_FIRMWARE_OUT='+wsl(OUT/'freertos'),
         'bash',wsl(HOST/'build_firmware_wsl.sh')],['BUILD_PASS_NOT_BOARD_TESTED'])


def execute(case):
    identity()
    source = 'baseline' if case == 'baseline' else 'candidate'
    cwd = OUT/source
    if case == 'corrupt':
        cwd = OUT/'corrupt'
        cwd.mkdir()
        for name in ['boot.memh','expected.memh']:
            shutil.copy2(OUT/'candidate'/name,cwd/name)
    m = read(OUT/source/'FIRMWARE.json')
    for path,digest in m['sha256'].items():
        if sha(Path(path)) != digest:
            raise RuntimeError('firmware identity changed')
    flags = ['+expected_reads='+str(4096 if case=='baseline' else 1024)]
    if case == 'corrupt': flags += ['+corrupt']
    row = step(case,[BIN/'vsim.exe','-batch','-modelsimini',OUT/'modelsim.ini',
        '-onfinish','stop','work.tb_crc_cpu',*flags,'-do',
        result_gate('CPU_CRC32_READBACK_PASS',cwd/'qualification.done')],
        ['CPU_CRC32_READBACK_PASS'],cwd=cwd)
    text = (OUT/(case+'.log')).read_text(errors='replace')
    if '** Fatal' in text or (cwd/'qualification.done').read_text().strip()!='CPU_CRC32_READBACK_PASS':
        raise RuntimeError('RTL result gate failure')
    row.update(status='PASS_REAL_CPU_DDR_READBACK_NOT_SD',metrics=read(cwd/'metrics.json'))
    write(OUT/(case+'.json'),row)


def archive():
    identity()
    cases = {n:read(OUT/(n+'.json')) for n in ['baseline','candidate','corrupt']}
    baseline,candidate = [cases[n]['metrics'] for n in ['baseline','candidate']]
    if (baseline['crc32'] != identity()['weight_crc32'] or candidate['crc32'] != baseline['crc32']
            or candidate['crc_cycles'] >= baseline['crc_cycles'] or not cases['corrupt']['metrics']['corrupt_rejected']):
        raise RuntimeError('no measured CRC gain or invalid result')
    mapping = (OUT/'freertos/freertos_demo.map').read_text()
    address = lambda sym: int(re.findall(r'^\s*(0x[0-9a-f]+)\s+'+sym+r'(?:\s|$)',mapping,re.M)[-1],16)
    end,workspace,stack = [address(s) for s in ['__image_end','__ddr_bss_end','__stack_limit']]
    if not 0x84300000<end<=0x84340000 or not 0x84200000<workspace<stack==0x8420f000:
        raise RuntimeError('firmware link layout invalid')
    EVIDENCE.mkdir(exist_ok=False)
    for path in OUT.iterdir():
        if path.suffix in ['.json','.log','.c','.h','.sv']:
            shutil.copy2(path,EVIDENCE/path.name)
    for name in ['baseline','candidate','corrupt']:
        for filename in ['metrics.json','firmware.map','FIRMWARE.json']:
            p=OUT/name/filename
            if p.exists():shutil.copy2(p,EVIDENCE/(name+'_'+filename))
    for name in ['C10_FIRMWARE_BUILD_RESULT.json','freertos_demo.map']:
        shutil.copy2(OUT/'freertos'/name,EVIDENCE/('freertos_'+name))
    ratio = baseline['crc_cycles']/candidate['crc_cycles']
    write(EVIDENCE/'RESULT.json',{'status':'PASS_CPU_CRC_OPTIMIZATION_NOT_FULL_MODEL_SD',
          'decision':'KEEP_LOADER_ONLY_NO_RTL_OR_EDA', 'cases':cases,'cpu_hz':125000000,
          'read_reduction_percent':75,'hardware_cycle_speedup':round(ratio,6),
          'crc_cycle_reduction_percent':round(100*(1-1/ratio),6),
          'sample_bytes':4096,'readback_full_model_words':72378368//4,
          'scope':identity()['scope'],'full72mb':'HOST_FATFS_BYTE_EXACT_WITH_NEGATIVES_ONLY',
          'linked_app_end':hex(end),'app_free_bytes':0x84340000-end,'workspace_end':hex(workspace),
          'stack_limit':hex(stack),'full_model_actual_cpu_sd':'PENDING','board':'PENDING',
          'inputs_sha256':identity()['sha256'],
          'evidence_sha256':{p.name:sha(p) for p in EVIDENCE.iterdir() if p.is_file()},
          'reproduce':'py -3 tools/run_c10_payload_crc.py prepare, host, build, run --case baseline/candidate/corrupt, archive; existing outputs immutable'})


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('stage',choices=['prepare','build','host','run','archive'])
    ap.add_argument('--case',choices=['baseline','candidate','corrupt'],default='candidate')
    args=ap.parse_args()
    {'prepare':prepare,'build':build,'host':host,'run':lambda:execute(args.case),'archive':archive}[args.stage]()
