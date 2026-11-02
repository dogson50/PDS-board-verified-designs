"""Prepare full-graph numerical and real-weight transport artifacts; no board I/O."""
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import zlib

HERE=Path(__file__).resolve().parent
BASE=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
OUT=BASE/'npu_full74_board_20261102_r1'
DATA=Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload')
MODEL=BASE.parent/'deployment_r1/sd_model_only/C10/MODEL.BIN'
EVIDENCE=HERE.parents[1]/'evidence/C10_RC2_NPU_FULL74_BOARD_20261102'


def read(path):
    return json.loads(Path(path).read_text('utf-8-sig'))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def wsl(path):
    path=Path(path)
    return '/mnt/'+path.drive[0].lower()+path.as_posix()[2:]


def step(label,command,budget):
    run=subprocess.run(command,capture_output=True,timeout=budget)
    for suffix,content in [('stdout',run.stdout),('stderr',run.stderr)]:
        (OUT/(label+'.'+suffix)).write_bytes(content)
    assert run.returncode==0,(label,run.stderr[-3000:])
    return dict(command=command,exit_code=run.returncode)


def main():
    global OUT,EVIDENCE
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--revision',type=int,default=1)
    args=parser.parse_args()
    assert args.revision>0
    if args.revision!=1:
        OUT=OUT.with_name('npu_full74_board_20261102_r%d'%args.revision)
        EVIDENCE=EVIDENCE/('r%d'%args.revision)
    assert not OUT.exists(), 'Never overwrite an earlier experiment'
    passed=read(HERE.parents[1]/'evidence/C10_RC2_NPU_PREFIX_BOARD_20261102/board_r2/RESULT.json')
    assert passed['exact_compared_bytes']==2457600 and passed['status'].startswith('PASS_REAL_CPU_NPU')
    graph=read(DATA/'connected_graph.json')['ops']
    oracle=read(DATA/'RAW_ORACLE.json')['ops']
    assert len(graph)==len(oracle)==74
    OUT.mkdir()
    index={'input':0,**{o['name']:o['id']+1 for o in graph}}

    def view(v):
        return '{%d,%d,%d}'%(index[v['tensor']],v['groups'],v['offset'])

    config=['static const Layer layers[74]={']
    payload=bytearray()
    spans=[]
    tails=[]
    with MODEL.open('rb') as model:
        for op,reference in zip(graph,oracle):
            views=op['source_views']['segments']
            assert len(views)<=4 and all(index[v['tensor']]<=op['id'] for v in views)
            fields=[op[k] for k in ['id','kind','h','w','src_h','src_w','cin','cout','k','stride','shift','activation']]
            fields += [max(0,op[k]-0x02800000) for k in ['weight','bias']]
            fields += [op['bytes'],op['gold_offset'],reference['raw_offset']&0xffffffff,reference['quant_offset']&0xffffffff]
            sv=','.join([view(v) for v in views]+['{0,0,0}']*(4-len(views)))
            bv=view(op['source1_view']['segments'][0]) if op['kind']==2 else '{0,0,0}'
            config.append('{'+','.join(str(v)+'u' for v in fields)+',{{'+sv+'}},'+bv+'},')
            tails.append(dict(offset=op['dst']+op['bytes'],bytes=32,role='transaction_tail_zero_not_computed_output'))
            if op['kind']!=1:
                continue
            for oc in range((op['cout']+15)//16):
                for ic in range((op['cin']+15)//16):
                    count=op['k']**2*min(16,op['cin'])*16
                    address=op['weight']+oc*0x20000+ic*4096
                    model.seek(address-0x02800000)
                    value=model.read(count)
                    assert len(value)==count and address%32==0
                    extra=(-count)%32
                    if extra:
                        assert model.read(extra)==bytes(extra)
                    spans.append(dict(offset=address,bytes=count+extra,payload_offset=len(payload),op=op['id'],role='weight',crc32='%08x'%zlib.crc32(value+bytes(extra))))
                    payload.extend(value+bytes(extra))
                address=op['bias']+oc*64
                model.seek(address-0x02800000)
                value=model.read(64)
                assert len(value)==64
                spans.append(dict(offset=address,bytes=64,payload_offset=len(payload),op=op['id'],role='bias',crc32='%08x'%zlib.crc32(value)))
                payload.extend(value)
    config.append('};')
    (OUT/'full74_reference_config.h').write_text('\n'.join(config)+'\n','utf-8')
    (OUT/'weights.bin').write_bytes(payload)
    for name in ['silu.bin','input_tile.bin','resize.bin']:
        shutil.copy2(BASE/'npu_prefix_board_20261102_r2'/name,OUT/name)
    steps={}
    steps['compile']=step('compile',['wsl','-d','Ubuntu-A','--','g++','-std=c++17','-O3','-march=native',
        '-Wall','-Wextra','-Werror','-I'+wsl(OUT),wsl(HERE/'npu_full74_reference.cpp'),'-o',wsl(OUT/'reference')],60)
    steps['reference']=step('reference',['wsl','-d','Ubuntu-A','--',wsl(OUT/'reference'),wsl(OUT),wsl(DATA),wsl(MODEL)],180)
    gold=[]
    for op in graph:
        path=OUT/('op%d_act.bin'%op['id'])
        assert path.stat().st_size==op['bytes']
        gold.append(dict(op=op['id'],offset=op['dst'],bytes=op['bytes'],crc32='%08x'%zlib.crc32(path.read_bytes()),sha256=sha(path)))
    for i in range(2):
        assert gold[i]['sha256']==passed['numeric'][i]['sha256'], 'New full-graph oracle disagrees with prefix board'
    result=dict(status='PASS_OFFLINE_ORIGINAL74_RAW_QUANT_ACT_AND_COLORBAR74_ORACLE_NOT_BOARD',
        recorded=datetime.now().astimezone().isoformat(),steps=steps,
        source_sha256={str(p):sha(p) for p in [Path(__file__),HERE/'npu_full74_reference.cpp',DATA/'connected_graph.json',DATA/'RAW_ORACLE.json',MODEL]},
        real_weight_transport_bytes=len(payload),weights_sha256=sha(OUT/'weights.bin'),
        weight_spans=spans,transaction_tail_initialization=tails,golden=gold,
        input='Same real colorbar already board-qualified for prefix; new whole-graph oracle must match original74 first',
        computed_tensor_bytes_in_payload=0,static_weights_resident_after_load=True,
        board_status='NOT_EXECUTED',firmware_status='NOT_BUILT',post_status='NEW_INPUT_POST_ORACLE_NOT_YET_PREPARED',
        scope='Numerical host calculation and static weight pack only. Not RTL simulation,SD loading,Graph74 board or face qualification.',
        next='Build bounded UART static-weight loader and74op CPU driver; audit all required initialization/DDR read extents and post reference before board authorization')
    (OUT/'PREPARED.json').write_text(json.dumps(result,indent=2)+'\n','utf-8')
    EVIDENCE.mkdir(parents=True,exist_ok=False)
    for name in ['PREPARED.json','compile.stdout','compile.stderr','reference.stdout','reference.stderr','full74_reference_config.h']:
        shutil.copy2(OUT/name,EVIDENCE/name)
    print(json.dumps(dict(status=result['status'],weight_bytes=len(payload),weight_spans=len(spans),ops=len(gold)),indent=2))


if __name__=='__main__':
    main()
