"""Offline real-image Graph74/CPU-post/OSD package; never accesses the board."""
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import zlib

import npu_full74_post_reference as postref
import prepare_npu_full74 as full

HERE=Path(__file__).resolve().parent
BASE=full.BASE
FROZEN=BASE/'npu_full74_board_20261102_r3'
DATA=full.DATA
OUT=BASE/'npu_target_osd_20261102_r1'
EVIDENCE=HERE.parents[1]/'evidence/C10_RC2_NPU_TARGET_OSD_20261102'
POST_ATTEMPT=1
read=full.read
sha=full.sha
wsl=full.wsl


def write(path,value):
    path.write_text(json.dumps(value,indent=2)+'\n','utf-8')


def step(label,command,budget=60,cwd=None):
    run=subprocess.run([str(v) for v in command],capture_output=True,timeout=budget,cwd=cwd)
    for suffix,data in [('stdout',run.stdout),('stderr',run.stderr)]:
        (OUT/(label+'.'+suffix)).write_bytes(data)
    if run.returncode:
        raise RuntimeError(label+' failed; original logs retained: '+str(OUT))
    return dict(command=[str(v) for v in command],exit_code=run.returncode)


def check_frozen():
    board=read(HERE.parents[1]/'evidence/C10_RC2_NPU_FULL74_BOARD_20261102/board_r1/RESULT.json')
    package=FROZEN/'board_package'
    assert sha(package/'PACKAGE.json')==board['package_manifest_sha256']
    manifest=read(package/'PACKAGE.json')
    for item in manifest['files']:
        assert sha(package/item['path'])==item['sha256'],item['path']
    return manifest


def preprocess(raw):
    tile=bytearray(6553600)
    resize=bytearray(640*640*3)
    for y in range(640):
        for x in range(640):
            rgb=raw[(((y-140)*2)*1280+x*2)*3:(((y-140)*2)*1280+x*2)*3+3] if 140<=y<500 else b'\x72'*3
            resize[(y*640+x)*3:(y*640+x)*3+3]=rgb
            for c,v in enumerate(rgb):
                tile[postref.tile(y,x,c,640,640)]=min(127,(v*128+127)//255)
    return bytes(tile),bytes(resize)


def prepare():
    frozen=check_frozen()
    assert not OUT.exists(),'Use a new revision; never overwrite an experiment'
    OUT.mkdir()
    model=DATA/'connected_model.hex'
    raw=bytearray(1280*720*3)
    seen=bytearray(len(raw))
    for line in model.read_text().splitlines():
        fields=line.split()
        if len(fields)!=2:
            continue
        address=int(fields[0],16)-0x02800000
        if 0<=address<len(raw):
            value=bytes.fromhex(fields[1])[::-1]
            assert address+len(value)<=len(raw) and not any(seen[address:address+len(value)])
            raw[address:address+len(value)]=value
            seen[address:address+len(value)]=b'\1'*len(value)
    assert all(seen),'Incomplete original camera image'
    original_tile,_=preprocess(raw)
    with (DATA/'connected_reference.bin').open('rb') as stream:
        assert original_tile==stream.read(6553600),'Original camera/preprocess differs from frozen Golden'
    frame=bytearray(1280*720*2)
    expanded=bytearray(len(raw))
    words=bytearray(1280*720*4)
    for i,(r,g,b) in enumerate(zip(raw[0::3],raw[1::3],raw[2::3])):
        packed=((r>>3)<<11)|((g>>2)<<5)|(b>>3)
        struct.pack_into('>H',frame,i*2,packed)
        r5,g6,b5=packed>>11,(packed>>5)&63,packed&31
        r,g,b=(r5<<3)|(r5>>2),(g6<<2)|(g6>>4),(b5<<3)|(b5>>2)
        expanded[i*3:i*3+3]=bytes([r,g,b])
        struct.pack_into('<I',words,i*4,(r<<16)|(g<<8)|b)
    tile,resize=preprocess(expanded)
    for name,value in [('target_frame.rgb565',frame),('expanded_words.bin',words),
                       ('input_tile.bin',tile),('resize.bin',resize),('original_camera.rgb',raw)]:
        (OUT/name).write_bytes(value)
    for name in ['weights.bin','silu.bin','full74_reference_config.h']:
        shutil.copy2(FROZEN/name,OUT/name)
    compile_cmd=['wsl','-d','Ubuntu-A','--','g++','-std=c++17','-O3','-march=native',
        '-Wall','-Wextra','-Werror','-I'+wsl(OUT),wsl(HERE/'npu_full74_reference.cpp'),'-o',wsl(OUT/'reference')]
    steps=[step('reference_compile',compile_cmd),step('reference',
        ['wsl','-d','Ubuntu-A','--',wsl(OUT/'reference'),wsl(OUT),wsl(DATA),wsl(full.MODEL)],180)]
    graph=read(DATA/'connected_graph.json')['ops']
    gold=[]
    for op in graph:
        path=OUT/('op%d_act.bin'%op['id'])
        assert path.stat().st_size==op['bytes']
        products=op['h']*op['w']*op['cin']*op['cout']*op['k']**2 if op['kind']==1 else 0
        gold.append(dict(op=op['id'],offset=op['dst'],bytes=op['bytes'],products=products,
                         crc32='%08x'%zlib.crc32(path.read_bytes()),sha256=sha(path)))
    exponents=[int(v,16) for v in (postref.ROMS/'cy_exp.mem').read_text().split()]
    sigmoid=[int(v,16) for v in (postref.ROMS/'cy_sigmoid.mem').read_text().split()]
    original=(DATA/'connected_reference.bin').read_bytes()
    def heads(target):
        rows=[]
        for h,stride,bi,ci in [(80,8,58,61),(40,16,64,67),(20,32,70,73)]:
            values=[]
            for i in [bi,ci]:
                op=graph[i]
                values.append((OUT/('op%d_act.bin'%i)).read_bytes() if target else original[op['gold_offset']:op['gold_offset']+op['bytes']])
            rows.append((h,stride,*values))
        return rows
    checked=postref.evaluate(heads(False),exponents,sigmoid)
    assert checked==read(DATA/'connected_post_reference.json')
    target=postref.evaluate(heads(True),exponents,sigmoid)
    write(OUT/'POST_REFERENCE.json',dict(original=checked,target=target))
    assert 0<target['kept']==len(target['detections'])<=8,'Target must produce nonzero boxes within OSD capacity'
    prepared=read(FROZEN/'PREPARED.json')
    result=dict(status='PASS_ORIGINAL74_RAW_QUANT_ACT_AND_TARGET74_NONZERO_ORACLE_NOT_BOARD',
        recorded=datetime.now().astimezone().isoformat(),source_commit=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
        source_sha256={str(p):sha(p) for p in [Path(__file__),HERE/'npu_full74_reference.cpp',HERE/'npu_full74_post_reference.py',
            DATA/'connected_graph.json',DATA/'RAW_ORACLE.json',model,full.MODEL,postref.ROMS/'cy_exp.mem',postref.ROMS/'cy_sigmoid.mem']},
        input_contract=dict(frame_id=0,rgb565_bytes=len(frame),input_sha256=sha(OUT/'target_frame.rgb565'),
            expanded_crc32='%08x'%zlib.crc32(words),expanded_sha256=sha(OUT/'expanded_words.bin'),
            preprocessing='1280x720 network-order RGB565; bit-replicate to00RRGGBB; even XY decimation;640x360 with140px114 padding;round(pixel*128/255),sat127;TILE4x16',
            original_preprocess_exact=True,target_differs_from_original=tile!=original_tile),
        real_weight_transport_bytes=frozen['real_weight_transport_bytes'],weights_sha256=frozen['weights_sha256'],
        weight_spans=prepared['weight_spans'],transaction_tail_initialization=prepared['transaction_tail_initialization'],
        golden=gold,post_reference=dict(original=checked,target=target),steps=steps,board_actions=0)
    write(OUT/'PREPARED.json',result)
    print(json.dumps(dict(status=result['status'],post=target),indent=2))


def build():
    check_frozen()
    prepared=read(OUT/'PREPARED.json')
    firmware=OUT/'firmware'
    firmware.mkdir()
    graph=read(DATA/'connected_graph.json')['ops']
    post=prepared['post_reference']['target']
    header=['#include <stdint.h>','#define FULL74_TARGET_OSD 1',
        '#define FULL74_SPANS %du'%len(prepared['weight_spans']),
        '#define FULL74_PAYLOAD_CRC 0x%08xu'%zlib.crc32((OUT/'weights.bin').read_bytes()),
        '#define FULL74_INPUT_CRC 0x%08xu'%zlib.crc32((OUT/'input_tile.bin').read_bytes()),
        '#define FULL74_RESIZE_CRC 0x%08xu'%zlib.crc32((OUT/'resize.bin').read_bytes()),
        'struct full74_op {uint32_t weight,bias,cin,cout,k,dst,bytes,crc,products;};',
        'static const struct full74_op full74_ops[74]={']
    for op,gold in zip(graph,prepared['golden']):
        row=[op[k] for k in ['weight','bias','cin','cout','k','dst','bytes']]+[int(gold['crc32'],16),gold['products']]
        header.append('{'+','.join('0x%08xu'%v for v in row)+'},')
    macs=sum(g['products'] for g in prepared['golden'])
    header+=['};','#define FULL74_MACS_LO 0x%08xu'%(macs&0xffffffff),
        '#define FULL74_MACS_HI 0x%08xu'%(macs>>32),'static const unsigned full74_heads[6]={58,61,64,67,70,73};']
    config=[(0x610,graph[58]['dst']),(0x614,graph[61]['dst']),(0x618,0x00500050),(0x61c,8),
        (0x620,graph[64]['dst']),(0x624,graph[67]['dst']),(0x628,0x00280028),(0x62c,16),
        (0x630,graph[70]['dst']),(0x634,graph[73]['dst']),(0x638,0x00140014),(0x63c,32),(0x640,26214)]
    expected=[(0x604,post['positions']),(0x674,post['pre_nms']),(0x678,post['candidates']),
        (0x67c,post['checksum']),(0x680,post['kept']),(0x69c,post['pairs']),(0x6a0,post['signature'])]
    for name,variable,rows in [('CONFIGS','full74_post_config',config),('CHECKS','full74_post_expected',expected)]:
        header+=['#define FULL74_POST_%s %du'%(name,len(rows)),'static const uint32_t %s[%d][2]={'%(variable,len(rows))]
        header+=['{0x%08xu,0x%08xu},'%r for r in rows]+['};']
    (firmware/'full74_config.h').write_text('\n'.join(header)+'\n','utf-8')
    for name in ['npu_full74.c','video_diag_snapshot.c','npu_target_osd.h']:
        shutil.copy2(HERE/name,firmware/name)
    for name in ['start.S','link.ld']:
        shutil.copy2(FROZEN/'firmware_r1'/name,firmware/name)
    steps=[step('firmware_compile',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc',
        '-march=rv32im_zicsr','-mabi=ilp32','-O2','-Wall','-Wextra','-Werror',
        '-ffreestanding','-fno-builtin','-nostdlib','-mno-relax','-msmall-data-limit=0',
        '-Wl,--no-relax','-T',wsl(firmware/'link.ld'),wsl(firmware/'start.S'),wsl(firmware/'npu_full74.c'),
        '-lgcc','-o',wsl(firmware/'npu_full74.elf')]),step('firmware_binary',
        ['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',wsl(firmware/'npu_full74.elf'),wsl(firmware/'npu_full74.bin')])]
    image=firmware/'npu_full74.bin'
    assert 0<image.stat().st_size<0xd000 and macs==4371456000
    write(OUT/'BUILT.json',dict(status='PASS_RV32_BUILD_NOT_CPU_SIM_OR_BOARD',firmware_bytes=image.stat().st_size,
        firmware_sha256=sha(image),steps=steps,macs=macs,computed_output_preload_bytes=0,
        source_sha256={p.name:sha(p) for p in firmware.iterdir() if p.suffix not in ['.elf','.bin']}))
    print('PASS_RV32_BUILD',image.stat().st_size,sha(image))


def verify():
    read(OUT/'BUILT.json')
    post=read(OUT/'POST_REFERENCE.json')['target']
    rows=[]
    mapped=[]
    for d in post['detections']:
        rows.extend([d[k] for k in ['x1','y1','x2','y2']]+[(d['cls']<<16)|d['score'],d['anchor']])
        mapped.extend([d['x1']*2,max(0,min(720,(d['y1']-140)*2)),d['x2']*2,max(0,min(720,(d['y2']-140)*2))])
    (OUT/'detections.hex').write_text(''.join('%08x\n'%v for v in rows),'ascii')
    (OUT/'mapped_boxes.hex').write_text(''.join('%08x\n'%v for v in mapped),'ascii')
    steps=[step('host_compile',['wsl','-d','Ubuntu-A','--','g++','-std=c++17','-O2','-Wall','-Wextra','-Werror',
        '-fsanitize=address,undefined','-I'+wsl(HERE),wsl(HERE/'npu_target_osd_host.cpp'),'-o',wsl(OUT/'osd_host')]),
        step('host',['wsl','-d','Ubuntu-A','--',wsl(OUT/'osd_host'),wsl(OUT/'detections.hex'),wsl(OUT/'osd_writes.txt')])]
    # Replay only writes emitted by the actual firmware helper into unchanged RTL.
    folder=OUT/'osd_rtl'
    folder.mkdir()
    for name in ['vision_detection_osd.sv','tb_npu_target_osd.sv']:
        shutil.copy2(HERE/name,folder/name)
    for name in ['osd_writes.txt','mapped_boxes.hex']:
        shutil.copy2(OUT/name,folder/name)
    steps.append(step('osd_compile',['wsl','-d','Ubuntu-A','--cd',wsl(folder),'--','verilator','--binary','--timing',
        '--assert','-Wno-fatal','-j','2','--top-module','tb_npu_target_osd','--Mdir',wsl(folder/'obj'),
        'vision_detection_osd.sv','tb_npu_target_osd.sv'],180))
    steps.append(step('osd',['wsl','-d','Ubuntu-A','--cd',wsl(folder),'--',wsl(folder/'obj/Vtb_npu_target_osd'),
        '+count=%d'%post['kept']],60))
    assert b'TARGET_OSD_FULL720P_PASS' in (OUT/'osd.stdout').read_bytes()
    steps.append(step('protocol_tests',[sys.executable,'-B',HERE/'test_npu_target_osd.py']))
    write(OUT/'VERIFIED.json',dict(status='PASS_HOST_HELPER_FAULTS_AND_RTL_FULL720P_REPLAY_NOT_CPU_OR_BOARD',
        steps=steps,osd_source_sha256=sha(HERE/'vision_detection_osd.sv'),
        helper_sha256=sha(HERE/'npu_target_osd.h'),pixels=921600,detections=post['kept'],
        limits='Host mock supplies independent reference post records. Firmware helper emits writes replayed into actual RTL; not a same-runCPU/NPU/HDMI test.'))
    print('PASS_DIRECTED_HELPER_AND_FULL720P_OSD_REPLAY_NOT_BOARD')


def package():
    frozen=check_frozen()
    prepared=read(OUT/'PREPARED.json')
    built=read(OUT/'BUILT.json')
    verified=read(OUT/'VERIFIED.json')
    read(OUT/'POST_VERIFIED.json')
    assert verified['helper_sha256']==sha(HERE/'npu_target_osd.h')
    for name,digest in built['source_sha256'].items():
        assert sha(OUT/'firmware'/name)==digest
        if (HERE/name).is_file():
            assert sha(HERE/name)==digest,'Rebuild changed firmware source'
    dest=OUT/'board_package'
    dest.mkdir()
    for name in ['npu_full74_board_run.py','npu_full74_protocol.py','npu_prefix_board_run.py',
                 'video_three_frame.py','video_diag_decode.py','video_diag_board_run.py']:
        shutil.copy2(HERE/name,dest/name)
    for name in ['rc2_video_diag.sbit','rollback_prior_rc2.sbit']:
        shutil.copy2(FROZEN/'board_package'/name,dest/name)
    for p in (OUT/'firmware').iterdir():
        if p.suffix not in ['.elf']:
            shutil.copy2(p,dest/p.name)
    for name in ['weights.bin','target_frame.rgb565']+['op%d_act.bin'%i for i in [58,61,64,67,70,73]]:
        shutil.copy2(OUT/name,dest/name)
    manifest={key:frozen[key] for key in ['qualified_runtime','native_sender_sha256','board_link_sha256','bitstream_sha256']}
    manifest.update({key:prepared[key] for key in ['input_contract','real_weight_transport_bytes','weights_sha256','weight_spans','golden','post_reference']})
    manifest.update(status='READY_TARGET_OSD_OFFLINE_NOT_BOARD',target_osd=True,firmware_bytes=built['firmware_bytes'],
        firmware_sha256=built['firmware_sha256'],macs=built['macs'],computed_output_preload_bytes=0,
        initialized_tail_bytes=2368,board_gate='NEW explicit single target-OSD session required;one same-image volatile configuration,one real frame,stop first fault;noFlash/SD/retry/automatic rollback',
        scope='COCO80 reference image,notface/SD/rearm/productionFPS;CPU reads actual hardware post records and commitsOSD;physical visual result requires user confirmation')
    manifest['files']=[dict(path=p.name,bytes=p.stat().st_size,sha256=sha(p)) for p in sorted(dest.iterdir()) if p.is_file()]
    write(dest/'PACKAGE.json',manifest)
    steps=[step('package_precheck',[sys.executable,'-B',dest/'npu_full74_board_run.py','precheck'])]
    denied=subprocess.run([sys.executable,'-B',str(dest/'npu_full74_board_run.py'),'run','--authorize-full74'],capture_output=True,timeout=30)
    (OUT/'denied.stdout').write_bytes(denied.stdout)
    (OUT/'denied.stderr').write_bytes(denied.stderr)
    assert denied.returncode==1 and b'target-OSD board authorization required' in denied.stderr
    write(OUT/'PACKAGED.json',dict(status='PASS_OFFLINE_TARGET_PACKAGE_NOT_BOARD',package=str(dest),
        package_manifest_sha256=sha(dest/'PACKAGE.json'),firmware_bytes=built['firmware_bytes'],
        firmware_sha256=built['firmware_sha256'],input_contract=prepared['input_contract'],
        detections=prepared['post_reference']['target'],checks=steps,old_full74_permission_rejected=True,board_actions=0))
    EVIDENCE.mkdir(parents=True,exist_ok=False)
    for p in OUT.iterdir():
        if p.is_file() and (p.suffix in ['.json','.stdout','.stderr','.hex'] or p.name=='osd_writes.txt'):
            shutil.copy2(p,EVIDENCE/p.name)
    shutil.copy2(OUT/'firmware/full74_config.h',EVIDENCE/'full74_config.h')
    print('PASS_OFFLINE_PACKAGE',sha(dest/'PACKAGE.json'))


def verify_post():
    prepared=read(OUT/'PREPARED.json')
    read(OUT/'VERIFIED.json')
    graph=read(DATA/'connected_graph.json')['ops']
    post=prepared['post_reference']['target']
    folder=OUT/('post_rtl' if POST_ATTEMPT==1 else 'post_rtl_r%d'%POST_ATTEMPT)
    folder.mkdir()
    source=BASE/'rc2_video_diag_r1/source'
    sources=[]
    identities={}
    for name in ['bbl_npu_yolo_post_candidate.sv','post_dfl16_pipeline.sv','post_tile_ram128.sv']:
        original=source/name
        identities[str(original)]=sha(original)
        # ROM pathname translation only, in a disposable simulation copy.
        text=original.read_text().replace(postref.ROMS.as_posix(),wsl(postref.ROMS))
        path=folder/name
        path.write_text(text,'utf-8')
        sources.append(wsl(path))
    head_ids=[58,61,64,67,70,73]
    header=['#include <cstdint>',
        'static const unsigned head_op[6]={'+','.join(str(i) for i in head_ids)+'};',
        'static const unsigned head_base[6]={'+','.join(str(graph[i]['dst'])+'u' for i in head_ids)+'};']
    config=[(0x610,graph[58]['dst']),(0x614,graph[61]['dst']),(0x618,0x00500050),(0x61c,8),
        (0x620,graph[64]['dst']),(0x624,graph[67]['dst']),(0x628,0x00280028),(0x62c,16),
        (0x630,graph[70]['dst']),(0x634,graph[73]['dst']),(0x638,0x00140014),(0x63c,32),(0x640,26214)]
    expected=[(0x604,post['positions']),(0x674,post['pre_nms']),(0x678,post['candidates']),
        (0x67c,post['checksum']),(0x680,post['kept']),(0x69c,post['pairs']),(0x6a0,post['signature'])]
    detections=[[d[k] for k in ['x1','y1','x2','y2']]+[(d['cls']<<16)|d['score'],d['anchor']] for d in post['detections']]
    for name,rows in [('post_config',config),('post_expected',expected),('detection',detections)]:
        header+=['static const uint32_t %s[%d][%d]={'%(name,len(rows),len(rows[0]))]
        header+=['{'+','.join('0x%08xu'%v for v in row)+'},' for row in rows]+['};']
    (folder/'target_post_config.h').write_text('\n'.join(header)+'\n','utf-8')
    label='post_r%d_'%POST_ATTEMPT
    steps=[step(label+'compile',['wsl','-d','Ubuntu-A','--','verilator','--cc','--exe','--build',
        '--assert','-Wno-fatal','--unroll-count','1024','--unroll-stmts','100000',
        '-j','2','--top-module','npu_yolo_post_candidate','--Mdir',wsl(folder/'obj'),
        '-CFLAGS','-O2 -I'+wsl(folder),*sources,wsl(HERE/'npu_target_post_host.cpp')],180),
        step(label+'execute',['wsl','-d','Ubuntu-A','--',wsl(folder/'obj/Vnpu_yolo_post_candidate'),wsl(OUT),wsl(folder/'actual_detections.hex')],60)]
    assert [int(v,16) for v in (folder/'actual_detections.hex').read_text().split()]==[int(v,16) for v in (OUT/'detections.hex').read_text().split()]
    steps.append(step(label+'actual_helper',['wsl','-d','Ubuntu-A','--',wsl(OUT/'osd_host'),
        wsl(folder/'actual_detections.hex'),wsl(folder/'osd_writes.txt')]))
    shutil.copy2(OUT/'mapped_boxes.hex',folder/'mapped_boxes.hex')
    steps.append(step(label+'actual_osd',['wsl','-d','Ubuntu-A','--cd',wsl(folder),'--',
        wsl(OUT/'osd_rtl/obj/Vtb_npu_target_osd'),'+count=%d'%post['kept']]))
    assert b'TARGET_OSD_FULL720P_PASS' in (OUT/(label+'actual_osd.stdout')).read_bytes()
    write(OUT/'POST_VERIFIED.json',dict(status='PASS_REAL_POST_RTL_ACTUAL_RECORDS_HELPER_OSD_REPLAY_NOT_FULL_NPU_CPU_OR_BOARD',
        steps=steps,post_rtl_source_sha256=identities,rom_translation_only=True,
        detections=post,actual_records_sha256=sha(folder/'actual_detections.hex'),pixels=921600,
        source_sha256={str(p):sha(p) for p in [HERE/'npu_target_post_host.cpp',HERE/'npu_target_osd_host.cpp',
            HERE/'npu_target_osd.h',HERE/'tb_npu_target_osd.sv',HERE/'vision_detection_osd.sv']},
        limits='Six head tensors are independent-oracle preload to post-only RTL. Actual RTL post records go through native firmware helper and OSD RTL replay;not same-runNPU/CPU simulation or board.'))
    print('PASS_TARGET_POST_RTL_EXACT_ALL_FIELDS_AND_ACTUAL_RECORD_OSD_REPLAY')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage',choices=['prepare','build','verify','verify_post','package'])
    parser.add_argument('--revision',type=int,default=1)
    parser.add_argument('--post-attempt',type=int,default=1)
    args=parser.parse_args()
    assert args.revision>0
    assert args.post_attempt>0
    POST_ATTEMPT=args.post_attempt
    if args.revision!=1:
        OUT=OUT.with_name('npu_target_osd_20261102_r%d'%args.revision)
        EVIDENCE=EVIDENCE/('r%d'%args.revision)
    globals()[args.stage]()
