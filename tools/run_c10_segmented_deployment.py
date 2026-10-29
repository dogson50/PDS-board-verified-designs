"""Build and test the real FatFs segmented loader; never claims SD RTL/board."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import stat
import time

from run_c10_boot_placement import REPO, sha, write, read
from run_c10_sd_cpu import wsl

ROOT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/deployment_r1/segmented_r2')
EVIDENCE = REPO/'evidence/C10_SEGMENTED_DEPLOYMENT_20261029'
SW = REPO/'designs/v0.6.0-d750-175-camera-touch-integration/software'
FAT = REPO/'evidence/c10_firmware_build_20261029_r16/source/software/fatfs_cn'


def step(name, command, markers=(), budget=120):
    log = ROOT/(name+'.log')
    if log.exists():
        raise RuntimeError('immutable completed step: '+name)
    start = time.monotonic()
    with log.open('wb') as stream:
        try:
            code = subprocess.run(command, cwd=REPO, stdout=stream, stderr=subprocess.STDOUT, timeout=budget).returncode
        except subprocess.TimeoutExpired:
            code = None
    text = log.read_text(errors='replace')
    passed = code == 0 and all(marker in text for marker in markers)
    record = {'status':'PASS' if passed else 'FAIL', 'exit_code':code,
              'seconds':round(time.monotonic()-start,3), 'command':command,
              'log_sha256':sha(log), 'required_markers':markers}
    write(ROOT/(name+'.json'), record)
    print(json.dumps(record), flush=True)
    if not passed:
        raise RuntimeError('step failed: '+name)


def host():
    includes = [SW, FAT/'fs/fatfs', FAT/'drivers', FAT/'include',
                REPO/'designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc']
    sources = [SW/'c10_payload.c', FAT/'fs/fatfs/ff.c', FAT/'fs/fatfs/diskio.c',
               REPO/'tests/c10_payload_host/test_fatfs_segments.c']
    cmd = ['wsl','-d','Ubuntu-A','--','gcc','-std=c11','-O2','-Wall','-Wextra','-Werror','-DC10_PAYLOAD_HOST_TEST']
    cmd += ['-I'+wsl(p) for p in includes]+[wsl(p) for p in sources]+['-o',wsl(ROOT/'fatfs_test')]
    step('compile', cmd)
    step('full_fatfs', ['wsl','-d','Ubuntu-A','--',wsl(ROOT/'fatfs_test'),wsl(ROOT/'C10/MODEL.SEG'),
                       wsl(ROOT.parent/'sd_model_only/C10/MODEL.BIN')],
         ['mode=nominal result=0 expected=0', 'mode=data_corruption result=-6 expected=-6',
          'mode=zero_hole_corruption result=-6 expected=-6', 'FATFS_FULL_DDR_BYTES=72378368 expected=72378368',
          'C10_SEGMENT_REAL_FATFS_HOST=PASS NOT_RTL_NOT_BOARD'])
    write(ROOT/'HOST_INPUTS.json', {'scope':'REAL_FATFS_DISKIO_CPU_LOADER_HOST_VIRTUAL_FAT16_CARD_NOT_SD_RTL',
           'source_sha256':{str(p):sha(p) for p in sources+[SW/'c10_payload.h',SW/'c10_model_segments.h']},
           'compact_sha256':sha(ROOT/'C10/MODEL.SEG'),
           'prior_compile_failure':'Missing include soc_address_map.h; added current formal SoC header path; no code or protocol change'})


def firmware():
    step('firmware', ['wsl','-d','Ubuntu-A','--','env','C10_RUN_MODE=INFERENCE_RUN',
           'C10_SIM_ONLY_PRELOADED=0','C10_FIRMWARE_OUT='+wsl(ROOT/'firmware'),
           'bash',wsl(REPO/'tests/c10_payload_host/build_firmware_wsl.sh')],
           ['BUILD_PASS_NOT_BOARD_TESTED'], budget=180)


def archive():
    EVIDENCE.mkdir(exist_ok=True)
    for name in ['compile.json','compile.log','full_fatfs.json','full_fatfs.log','HOST_INPUTS.json',
                 'MANIFEST.json','firmware.json','firmware/C10_FIRMWARE_BUILD_RESULT.json', 'unit/RESULT.json','unit/run.log','unit/SHA256SUMS']:
        source = ROOT/name
        shutil.copy2(source, EVIDENCE/name.replace('/','_'))
    inputs = read(ROOT/'HOST_INPUTS.json')
    for path, digest in inputs['source_sha256'].items():
        if sha(Path(path)) != digest: raise RuntimeError('tested source changed')
    if (SW/'c10_model_segments.h').read_text() != (ROOT/'c10_model_segments.h').read_text():
        raise RuntimeError('firmware table does not match package')
    manifest = read(ROOT/'MANIFEST.json')
    # r2 used a misleading label: fragmented FAT chains split more reads.
    manifest['cost']['sd_cmds_compact_contiguous_aligned_estimate'] = manifest['cost'].pop('sd_cmds_compact_upper_bound', 4691)
    manifest['cost']['observed_fragmented_fatfs_dma_calls'] = 8049
    manifest['installed_header_sha256'] = sha(SW/'c10_model_segments.h')
    manifest['header_identity'] = 'EXACT_TEXT_AFTER_UNIVERSAL_NEWLINE_NORMALIZATION; Git working copy CRLF versus generator LF; both byte hashes retained'
    write(EVIDENCE/'MANIFEST.json', manifest)
    mapping = (ROOT/'firmware/freertos_demo.map').read_text()
    import re
    def address(symbol):
        return int(re.findall(r'^\s*(0x[0-9a-f]+)\s+'+symbol+r'(?:\s|$)', mapping, re.M)[-1], 16)
    end = address('__image_end'); workspace = address('__ddr_bss_end'); stack = address('__stack_limit')
    if not 0x84300000 < end <= 0x84340000 or not 0x84200000 < workspace < stack == 0x8420f000:
        raise RuntimeError('firmware link layout invalid')
    write(EVIDENCE/'RESULT.json', {'status':'PASS_BYTE_EXACT_REAL_FATFS_HOST_AND_RISCV_BUILD_NOT_BOARD',
        'logical_bytes':72378368, 'crc32':'ecb31740', 'host':read(ROOT/'full_fatfs.json'),
        'linked_memory':{'app_end':hex(end),'app_free_bytes':0x84340000-end,'private_workspace_end':hex(workspace),'stack_limit':hex(stack),'workspace_free_before_stack':stack-workspace},
        'firmware':read(ROOT/'firmware/C10_FIRMWARE_BUILD_RESULT.json'),
        'scope':'Real ff.c + diskio.c + c10_payload.c; fragmented virtual FAT16 sector transport. Not CPU instruction simulation, real SD controller, full74 of this firmware, or BOARD.',
        'artifacts':[{'path':str(p),'bytes':p.stat().st_size,'sha256':sha(p)} for p in ROOT.rglob('*')
                     if stat.S_ISREG(p.lstat().st_mode) and not (getattr(p.lstat(),'st_file_attributes',0) & 0x400)],
        'excluded_links':'WSL compiler aliases only; never follow reparse points for hashing or cleanup',
        'first_pack_failure':'segmented_r1 raw8021 runs exceeded4096 manifest bound; no transfer occurred. r2 retains short zero gaps as DATA, reducing table with byte-exact reconstruction.',
        'reproduce':'py tools/pack_c10_segments.py <new-dir>; recorded command arrays in compile/full_fatfs/firmware.json'})


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('stage',choices=['host','firmware','archive'])
    args = ap.parse_args()
    {'host':host,'firmware':firmware,'archive':archive}[args.stage]()
