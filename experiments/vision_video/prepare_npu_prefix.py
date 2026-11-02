"""Prepare a true learned-weight prefix board task offline; no device APIs."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import zlib

import video_three_frame as video

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
OUT = BASE / 'npu_prefix_board_20261102_r1'
FROZEN = BASE / 'rc2_video_diag_r1/timing_repair_r1'
DATA = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload')
MODEL = BASE.parent / 'deployment_r1/sd_model_only/C10/MODEL.BIN'
EVIDENCE = REPO / 'evidence/C10_RC2_NPU_PREFIX_BOARD_20261102'


def sha(path):
    digest = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024*1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def read(path):
    return json.loads(Path(path).read_text('utf-8-sig'))


def wsl(path):
    return '/mnt/' + path.drive[0].lower() + path.as_posix()[2:]


def step(name, command, budget=60):
    run = subprocess.run(list(map(str, command)), capture_output=True, timeout=budget)
    for suffix, data in [('stdout', run.stdout), ('stderr', run.stderr)]:
        (OUT / (name+'.'+suffix)).write_bytes(data)
    if run.returncode:
        raise RuntimeError(name+' failed; preserve first log: '+run.stderr.decode(errors='replace'))
    return dict(exit_code=run.returncode, command=list(map(str, command)),
                stdout_sha256=sha(OUT/(name+'.stdout')), stderr_sha256=sha(OUT/(name+'.stderr')))


def main():
    global OUT, EVIDENCE
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--revision', choices=['r1','r2'], default='r1')
    args = parser.parse_args()
    if args.revision == 'r2':
        OUT = OUT.with_name('npu_prefix_board_20261102_r2')
        EVIDENCE = EVIDENCE / 'r2'
    OUT.mkdir(exist_ok=False)
    package = OUT / 'board_package'
    package.mkdir()
    graph = read(DATA/'connected_graph.json')['ops']
    assert [(o['h'],o['w'],o['cin'],o['cout'],o['k'],o['stride'],o['shift']) for o in graph[:2]] == \
        [(320,320,3,16,3,2,6),(160,160,16,32,3,2,5)]
    manifest = read(FROZEN/'MANIFEST.json')
    binding = {}
    for item in manifest['inputs']:
        p = Path(item['path'])
        assert sha(p) == item['sha256'], str(p)
        binding[p.name] = str(p)
    assert sha(FROZEN/'board_package/rc2_video_diag.sbit') == video.BIT_SHA
    model_crc = read(REPO/'evidence/C10_RC2_VIDEO_BOARD_20261102/SOC_AUDIT.json')
    assert model_crc['model']['final_face_qualification'].startswith('NOT_PRESENT')
    segments, payload = [], bytearray()
    with MODEL.open('rb') as stream:
        for op in graph[:2]:
            groups = (op['cout']+15)//16
            spans = [(op['weight']+g*0x20000,op['k']**2*op['cin']*16) for g in range(groups)]
            spans += [(op['bias']+g*64,64) for g in range(groups)]
            for address, length in spans:
                assert address >= 0x04000000 and address % 16 == length % 16 == 0
                stream.seek(address-0x02800000)
                data = stream.read(length)
                assert len(data) == length
                segments.append(dict(offset=address, words=length//4, index=len(payload)//4))
                payload.extend(data)
    assert len(payload) == 5232
    (OUT/'weights.bin').write_bytes(payload)
    lut = bytes(int(v,16) for v in Path(binding['vision_graph_kernel.sv']).parent.parent.joinpath('silu.mem').read_text().split())
    assert len(lut) == 256
    (OUT/'silu.bin').write_bytes(lut)
    frame = video.expanded_words(0)
    resize, tiled = bytearray(640*640*3), bytearray(6553600)
    for y in range(640):
        for x in range(640):
            rgb = (114,114,114)
            if 140 <= y < 500:
                b,g,r,_ = frame[(((y-140)*2)*1280+x*2)*4:(((y-140)*2)*1280+x*2)*4+4]
                rgb = r,g,b
            for c, value in enumerate(rgb):
                resize[(y*640+x)*3+c] = value
                address = (((y//4*160+x//4)*16+y%4*4+x%4)*16+c)
                tiled[address] = min(127,(value*128+127)//255)
    (OUT/'input_tile.bin').write_bytes(tiled)
    (OUT/'resize.bin').write_bytes(resize)
    steps = {}
    steps['reference_compile'] = step('reference_compile', ['wsl','-d','Ubuntu-A','--','g++',
        '-std=c++17','-O2','-Wall','-Wextra','-Werror',wsl(HERE/'npu_prefix_reference.cpp'),'-o',wsl(OUT/'reference')])
    steps['reference'] = step('reference', ['wsl','-d','Ubuntu-A','--',wsl(OUT/'reference'),wsl(OUT),wsl(DATA)],120)
    golden = [dict(op=i,offset=graph[i]['dst'],bytes=graph[i]['bytes'],
                   crc32='%08x'%zlib.crc32((OUT/('op%d_act.bin'%i)).read_bytes()),
                   sha256=sha(OUT/('op%d_act.bin'%i))) for i in range(2)]
    header = ['#include <stdint.h>', '#define PREFIX_SEGMENTS 6u',
              '#define PREFIX_WEIGHTS_CRC 0x%08xu'%zlib.crc32(payload),
              '#define PREFIX_INPUT_CRC 0x%08xu'%zlib.crc32(tiled),
              '#define PREFIX_RESIZE_CRC 0x%08xu'%zlib.crc32(resize)]
    for o in golden:
        header += ['#define PREFIX_OP%d_OFFSET 0x%08xu'%(o['op'],o['offset']),
                   '#define PREFIX_OP%d_CRC 0x%su'%(o['op'],o['crc32'])]
    header += ['struct prefix_segment {uint32_t offset,words,index;};',
               'static const struct prefix_segment prefix_segments[6] = {']
    header += ['{0x%08xu,%du,%du},'%(s['offset'],s['words'],s['index']) for s in segments]
    header += ['};','static const uint32_t prefix_weights[1308] = {']
    header += [','.join('0x%08xu'%v[0] for v in struct.iter_unpack('<I',payload[i:i+32]))+',' for i in range(0,len(payload),32)]
    header += ['};']
    (package/'prefix_config.h').write_text('\n'.join(header)+'\n','utf-8')
    for name in ['npu_prefix.c','video_diag_snapshot.c','video_diag_decode.py',
                 'video_diag_board_run.py','video_three_frame.py','npu_prefix_board_run.py']:
        shutil.copy2(HERE/name,package/name)
    for name in ['start.S','link.ld','rc2_video_diag.sbit','rollback_prior_rc2.sbit']:
        shutil.copy2(FROZEN/'board_package'/name,package/name)
    for op in range(2):
        shutil.copy2(OUT/('op%d_act.bin'%op),package/('op%d_act.bin'%op))
    steps['firmware'] = step('firmware',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc',
        '-march=rv32im_zicsr','-mabi=ilp32','-O2','-ffreestanding','-fno-builtin','-nostdlib',
        '-mno-relax','-msmall-data-limit=0','-Wl,--no-relax','-T',wsl(package/'link.ld'),
        wsl(package/'start.S'),wsl(package/'npu_prefix.c'),'-lgcc','-o',wsl(package/'npu_prefix.elf')])
    steps['binary'] = step('binary',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy',
        '-O','binary',wsl(package/'npu_prefix.elf'),wsl(package/'npu_prefix.bin')])
    assert 0 < (package/'npu_prefix.bin').stat().st_size < 0xd000
    result = dict(status='PASS_OFFLINE_REFERENCE_AND_FIRMWARE_BUILD_NOT_CPU_OR_BOARD',
        bitstream_sha256=video.BIT_SHA, firmware_bytes=(package/'npu_prefix.bin').stat().st_size,
        firmware_sha256=sha(package/'npu_prefix.bin'), real_weights_bytes=5232,
        weights_sha256=sha(OUT/'weights.bin'), model_sha256=sha(MODEL),
        input_contract=video.input_contract()[0], golden=golden, segments=segments, steps=steps,
        preprocess_crc32=dict(tile='%08x'%zlib.crc32(tiled),resize='%08x'%zlib.crc32(resize)),
        source_sha256={str(p):sha(p) for p in [HERE/'npu_prefix.c',HERE/'npu_prefix_reference.cpp',Path(__file__)]},
        descriptor_sha256=sha(binding['vision_graph_config.sv']),
        address_contract='CPU0x90000000+offset -> DDRlocal0x10000000+offset; distinct physical window,not0x80000000 cache alias. NPU video client uses W0 bank0 directly.',
        original_golden='Scalar INT64 checks every RAW,quant andACT byte for original frozenop0/op1 before creating colorbar oracle',
        scope='Firmware loads only real weights/bias,never precomputed tensor; NPU start automatically executesop0/op1. UART-loaded small-prefix diagnostic,not replacement SD loader.',
        limits='Build/reference only; no new CPU simulation or board execution. Not full74,SD,post,NMS,face or rearm qualification.',
        board_gate='New explicit authorization for same-image SRAM configuration,firmware download,one frame and NPU start; stop first failure,no retry/Flash/SD')
    qualified=read(BASE/'board_three_frame_20261102_r2/board_package/PACKAGE.json')
    for key in ['qualified_runtime','native_sender_sha256','board_link_sha256']:
        result[key]=qualified[key]
    result['files']=[dict(path=p.name,bytes=p.stat().st_size,sha256=sha(p))
                     for p in sorted(package.iterdir()) if p.is_file()]
    (package/'PACKAGE.json').write_text(json.dumps(result,indent=2)+'\n','utf-8')
    steps['package_precheck']=step('package_precheck',[sys.executable,'-B',str(package/'npu_prefix_board_run.py'),'precheck'])
    denied=subprocess.run([sys.executable,'-B',str(package/'npu_prefix_board_run.py'),'run'],capture_output=True)
    (OUT/'denied.stdout').write_bytes(denied.stdout)
    (OUT/'denied.stderr').write_bytes(denied.stderr)
    assert denied.returncode==1 and b'Explicit one prefix board session authorization required' in denied.stderr
    result['unauthorized_run_rejected_before_hardware_import']=True
    result['package_manifest_sha256']=sha(package/'PACKAGE.json')
    (OUT/'PREPARED.json').write_text(json.dumps(result,indent=2)+'\n','utf-8')
    EVIDENCE.mkdir(exist_ok=False)
    for name in ['PREPARED.json','reference.stdout','reference.stderr','firmware.stdout','firmware.stderr',
                 'package_precheck.stdout','package_precheck.stderr','denied.stdout','denied.stderr','prefix_config.h']:
        p = package/name if name=='prefix_config.h' else OUT/name
        shutil.copy2(p,EVIDENCE/name)
    print(json.dumps(dict(status=result['status'],firmware_bytes=result['firmware_bytes'],golden=golden),indent=2))


if __name__ == '__main__':
    main()
