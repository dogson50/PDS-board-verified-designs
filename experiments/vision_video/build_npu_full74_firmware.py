"""Build the bounded learned-weight UART loader and74-op CPU diagnostic offline."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import zlib

HERE=Path(__file__).resolve().parent
BASE=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
OUT=BASE/'npu_full74_board_20261102_r3'
DATA=Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload')
EVIDENCE=HERE.parents[1]/'evidence/C10_RC2_NPU_FULL74_BOARD_20261102/firmware_r1'


def read(path):
    return json.loads(Path(path).read_text('utf-8-sig'))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def wsl(path):
    return '/mnt/'+path.drive[0].lower()+path.as_posix()[2:]


def main():
    firmware=OUT/'firmware_r1'
    assert not firmware.exists() and not EVIDENCE.exists()
    firmware.mkdir()
    graph=read(DATA/'connected_graph.json')['ops']
    prepared=read(OUT/'PREPARED.json')
    post=read(OUT/'POST_REFERENCE.json')['colorbar']
    assert post['kept']==0 and post['positions']==8400, 'This first diagnostic expects known no-detection colorbar'
    payload=(OUT/'weights.bin').read_bytes()
    headers=['#include <stdint.h>','#define FULL74_SPANS %du'%len(prepared['weight_spans']),
        '#define FULL74_PAYLOAD_CRC 0x%08xu'%zlib.crc32(payload),
        '#define FULL74_INPUT_CRC 0x%08xu'%zlib.crc32((OUT/'input_tile.bin').read_bytes()),
        '#define FULL74_RESIZE_CRC 0x%08xu'%zlib.crc32((OUT/'resize.bin').read_bytes()),
        'struct full74_op {uint32_t weight,bias,cin,cout,k,dst,bytes,crc,products;};',
        'static const struct full74_op full74_ops[74]={']
    total=0
    for op,gold in zip(graph,prepared['golden']):
        products=op['h']*op['w']*op['cin']*op['cout']*op['k']**2 if op['kind']==1 else 0
        total+=products
        row=[op[k] for k in ['weight','bias','cin','cout','k','dst','bytes']]+[int(gold['crc32'],16),products]
        headers.append('{'+','.join('0x%08xu'%n for n in row)+'},')
    headers+=['};','#define FULL74_MACS_LO 0x%08xu'%(total&0xffffffff),
              '#define FULL74_MACS_HI 0x%08xu'%(total>>32),
              'static const unsigned full74_heads[6]={58,61,64,67,70,73};']
    config=[(0x610,graph[58]['dst']),(0x614,graph[61]['dst']),(0x618,0x00500050),(0x61c,8),
            (0x620,graph[64]['dst']),(0x624,graph[67]['dst']),(0x628,0x00280028),(0x62c,16),
            (0x630,graph[70]['dst']),(0x634,graph[73]['dst']),(0x638,0x00140014),(0x63c,32),(0x640,26214)]
    expected=[(0x604,post['positions']),(0x674,post['pre_nms']),(0x678,post['candidates']),
              (0x67c,post['checksum']),(0x680,post['kept']),(0x69c,post['pairs']),(0x6a0,post['signature'])]
    for name,rows in [('CONFIGS',config),('CHECKS',expected)]:
        variable='full74_post_config' if name=='CONFIGS' else 'full74_post_expected'
        headers+=['#define FULL74_POST_%s %du'%(name,len(rows)),
                  'static const uint32_t %s[%d][2]={'%(variable,len(rows))]
        headers+=['{0x%08xu,0x%08xu},'%r for r in rows]+['};']
    (firmware/'full74_config.h').write_text('\n'.join(headers)+'\n','utf-8')
    for name in ['npu_full74.c','video_diag_snapshot.c']:
        shutil.copy2(HERE/name,firmware/name)
    prefix=BASE/'npu_prefix_board_20261102_r3/board_package'
    for name in ['start.S','link.ld']:
        shutil.copy2(prefix/name,firmware/name)
    gcc=['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc','-march=rv32im_zicsr','-mabi=ilp32',
         '-O2','-ffreestanding','-fno-builtin','-nostdlib','-mno-relax','-msmall-data-limit=0',
         '-Wl,--no-relax','-T',wsl(firmware/'link.ld'),wsl(firmware/'start.S'),wsl(firmware/'npu_full74.c'),
         '-lgcc','-o',wsl(firmware/'npu_full74.elf')]
    commands=[('compile',gcc),('binary',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy',
        '-O','binary',wsl(firmware/'npu_full74.elf'),wsl(firmware/'npu_full74.bin')])]
    for label,command in commands:
        run=subprocess.run(command,capture_output=True,timeout=60)
        for suffix,data in [('stdout',run.stdout),('stderr',run.stderr)]:
            (firmware/(label+'.'+suffix)).write_bytes(data)
        assert run.returncode==0,(label,run.stderr)
    image=firmware/'npu_full74.bin'
    assert 0<image.stat().st_size<0xd000
    for tail in prepared['transaction_tail_initialization']:
        assert not any(max(tail['offset'],op['dst'])<min(tail['offset']+tail['bytes'],op['dst']+op['bytes']) for op in graph)
    # Every group of every non-camera source must come from an earlier producer.
    producer={'input':dict(id=-1,h=640,w=640,bytes=6553600)}
    for op in graph:
        for key in ['source_views','source1_view']:
            if key not in op:
                continue
            for view in op[key]['segments']:
                source=producer[view['tensor']]
                assert source['id']<op['id']
                assert (view['offset']+view['groups'])*op['src_h']*op['src_w']*16<=source['bytes']
        producer[op['name']]=op
    result=dict(status='PASS_FIRMWARE_BUILD_AND_STATIC_SOURCE_COVERAGE_NOT_CPU_SIM_OR_BOARD',
        firmware_bytes=image.stat().st_size,firmware_sha256=sha(image),macs=total,
        source_sha256={str(p):sha(p) for p in [HERE/'npu_full74.c',Path(__file__),firmware/'full74_config.h']},
        transport_bytes=len(payload),spans=len(prepared['weight_spans']),
        initialized_tail_bytes=sum(t['bytes'] for t in prepared['transaction_tail_initialization']),
        computed_output_preload_bytes=0,
        initialization='Real weights/bias plus32B post-tensor transaction tails; actual preprocessing produces input/resize and earlier operators produce all intermediate data. Static bounds checked,existing poisoned-output CPU/Graph74 simulation retained; no new same-runSD claim.',
        gate='Host transport/gates still require directed validation and fresh package manifest before asking board authorization')
    (firmware/'BUILT.json').write_text(json.dumps(result,indent=2)+'\n','utf-8')
    EVIDENCE.mkdir(parents=True)
    for p in firmware.iterdir():
        if p.is_file() and p.suffix not in ['.elf','.bin']:
            shutil.copy2(p,EVIDENCE/p.name)
    print(json.dumps(result,indent=2))


if __name__=='__main__':
    main()
