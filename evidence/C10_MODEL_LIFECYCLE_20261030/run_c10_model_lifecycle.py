"""Verify application model partitions with real FatFs host I/O and RV32 build."""
import json
from pathlib import Path
import re
import shutil

import pack_c10_segments as package
import run_c10_segment_window as suite
from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl, windows

OUT = suite.EXP/'model_lifecycle_r1'
EVIDENCE = REPO/'evidence/C10_MODEL_LIFECYCLE_20261030'
SW, FAT, SOC = suite.SW, suite.FAT, suite.SOC


def main():
    manifest = read(REPO/'evidence/C10_SEGMENTED_DEPLOYMENT_20261029/MANIFEST.json')
    dense = Path(manifest['source'])
    compact = suite.EXP/'segmented_r2/C10/MODEL.SEG'
    if sha(dense) != manifest['source_sha256'] or sha(compact) != manifest['compact_sha256']:
        raise RuntimeError('frozen model changed')
    header = package.render_header(dense.read_bytes(), manifest['segments'], manifest['compact_bytes'])
    if header != (SW/'c10_model_segments.h').read_text():
        raise RuntimeError('installed layout not reproduced from original bytes')
    OUT.mkdir(exist_ok=False)
    suite.OUT = OUT
    sources = [SW/'c10_payload.c', SW/'c10_payload.h', SW/'c10_model_segments.h',
               SW/'npu_service.c', SW/'npu_service.h', SOC/'soc_address_map.h',
               REPO/'tests/c10_payload_host/test_fatfs_segments.c',
               REPO/'tests/c10_payload_host/test_payload_loader.c',
               REPO/'tests/c10_payload_host/build_firmware_wsl.sh',
               REPO/'tests/c10_payload_host/run.sh', REPO/'tools/pack_c10_segments.py',
               REPO/'tools/run_c10_model_lifecycle.py',
               FAT/'fs/fatfs/ff.c', FAT/'fs/fatfs/diskio.c']
    inputs = {str(p): sha(p) for p in sources}
    write(OUT/'PREPARED.json', {'status':'PREPARED_NOT_PASS', 'input_sha256':inputs,
          'model_sha256':manifest['source_sha256'], 'compact_sha256':manifest['compact_sha256'],
          'header':'EXACT_TEXT_REPRODUCED_FROM_FROZEN_DENSE_AND_SEGMENTS',
          'scope':'HOST_REAL_FATFS_AND_RISCV_BUILD_ONLY; no CPU instruction simulation, SD RTL, new Full74, rearm or BOARD',
          'budget':'host90s, unit120s, firmware180s; immutable output; stop first failure; no EDA'})

    def step(name, cmd, markers=(), budget=120):
        return suite.step(name, cmd, markers, budget, cwd=OUT)

    step('compile', ['wsl','-d','Ubuntu-A','--','gcc','-std=c11','-O2','-Wall','-Wextra','-Werror',
         '-DC10_PAYLOAD_HOST_TEST','-DC10_PAYLOAD_WINDOW_TEST','-DC10_MODEL_PART_TEST',
         *['-I'+wsl(p) for p in [SW,SOC,FAT/'fs/fatfs',FAT/'drivers',FAT/'include']],
         *[wsl(p) for p in [SW/'c10_payload.c',FAT/'fs/fatfs/ff.c',FAT/'fs/fatfs/diskio.c',
                           REPO/'tests/c10_payload_host/test_fatfs_segments.c']],
         '-o',wsl(OUT/'model_parts')])
    step('host', ['wsl','-d','Ubuntu-A','--',wsl(OUT/'model_parts'),wsl(compact),wsl(dense)],
         ['mode=nominal result=0 expected=0', 'mode=data_corruption result=-6 expected=-6',
          'mode=zero_hole_corruption result=-6 expected=-6',
          'WINDOW_STATIC_WEIGHTS result=0 crc=bf804191 untouched_camera_scratch=PASS',
          'WINDOW_LIFECYCLE_DDR_BYTES=72378368 expected=72378368',
          'C10_MODEL_PARTS_BAD_KIND_WEIGHTS_CAMERA_CRC_REJECT=PASS',
          'C10_SEGMENT_WINDOW_REAL_FATFS_HOST=PASS NOT_RTL_NOT_BOARD',
          'C10_SEGMENT_REAL_FATFS_HOST=PASS NOT_RTL_NOT_BOARD'], 90)
    step('unit', ['wsl','-d','Ubuntu-A','--','env','C10_PAYLOAD_TEST_OUT='+wsl(OUT/'unit'),
         'bash',wsl(REPO/'tests/c10_payload_host/run.sh')], ['C10_PAYLOAD_HOST_RESULT=PASS'])
    unit_cases = re.findall(r'^PAYLOAD_TEST_(\w+)=PASS$',(OUT/'unit/run.log').read_text(),re.M)
    if len(set(unit_cases)) != 32:raise RuntimeError('unit case coverage')
    step('freertos', ['wsl','-d','Ubuntu-A','--','env','C10_RUN_MODE=INFERENCE_RUN',
         'C10_SIM_ONLY_PRELOADED=0','C10_FIRMWARE_OUT='+wsl(OUT/'freertos'),
         'bash',wsl(REPO/'tests/c10_payload_host/build_firmware_wsl.sh')],
         ['BUILD_PASS_NOT_BOARD_TESTED'], 180)
    firmware = read(OUT/'freertos/C10_FIRMWARE_BUILD_RESULT.json')
    for key in ['elf','app_bin','bundle']:
        item = firmware[key]
        if sha(windows(item['path'])) != item['sha256']:raise RuntimeError('firmware artifact identity')
    mapping = (OUT/'freertos/freertos_demo.map').read_text()
    def address(symbol):
        return int(re.findall(r'^\s*(0x[0-9a-f]+)\s+'+symbol+r'(?:\s|$)',mapping,re.M)[-1],16)
    end, workspace, stack = [address(n) for n in ['__image_end','__ddr_bss_end','__stack_limit']]
    if not 0x84300000 < end <= 0x84340000 or not 0x84200000 < workspace < stack == 0x8420f000:
        raise RuntimeError('firmware link layout')
    if any(sha(Path(p)) != digest for p,digest in inputs.items()):
        raise RuntimeError('source changed during validation')
    EVIDENCE.mkdir(exist_ok=False)
    (EVIDENCE/'.gitattributes').write_text('* -text -whitespace\n')
    for p in OUT.iterdir():
        if p.suffix in ['.json','.log']:shutil.copy2(p,EVIDENCE/p.name)
    for name in ['run.log','RESULT.json','SHA256SUMS']:
        shutil.copy2(OUT/'unit'/name,EVIDENCE/('unit_'+name))
    for name in ['C10_FIRMWARE_BUILD_RESULT.json','freertos_demo.map']:
        shutil.copy2(OUT/'freertos'/name,EVIDENCE/('freertos_'+name))
    for p in sources:
        shutil.copy2(p,EVIDENCE/p.name)
    write(EVIDENCE/'RESULT.json', {'status':'PASS_MODEL_PARTS_REAL_FATFS_HOST_AND_FREERTOS_BUILD_ONLY',
          'logical_bytes':72378368, 'static_weight_bytes':47212544, 'camera_bytes':2764800,
          'scratch_bytes':22401024, 'unit_cases':unit_cases, 'firmware':firmware,
          'app_free_bytes':0x84340000-end, 'workspace_end':hex(workspace),
          'source_sha256':inputs, 'scope':read(OUT/'PREPARED.json')['scope'],
          'endpoint':'PRODUCTION_ONE_SHOT_UNCHANGED; no reset/rearm API or continuous frame claim',
          'full_model_cpu_sd_freertos':'PENDING', 'new_binary_full74':'PENDING', 'board':'PENDING',
          'evidence_sha256':{p.name:sha(p) for p in EVIDENCE.iterdir() if p.is_file()},
          'reproduce':'py -3 tools/run_c10_model_lifecycle.py (new isolated output required)'})
    print(json.dumps({'status':'PASS_MODEL_PARTS_HOST_BUILD_ONLY', 'app_bytes':firmware['app_bin']['bytes'],
                      'app_free_bytes':0x84340000-end}),flush=True)


if __name__ == '__main__':
    main()
