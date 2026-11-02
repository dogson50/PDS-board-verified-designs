"""Tensor-level integer DFL/sigmoid/top300/NMS oracle, checked on frozen detections."""
import argparse
import hashlib
import json
from pathlib import Path

DATA=Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload')
ROMS=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/rc2_video_diag_r1/rtl/post')


def read(path):
    return json.loads(Path(path).read_text('utf-8-sig'))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def tile(y,x,c,h,w):
    return ((((c//16*(h//4)+y//4)*(w//4)+x//4)*16+y%4*4+x%4)*16+c%16)


def signed(v):
    return v if v<128 else v-256


def evaluate(heads,exponents,sigmoid):
    candidates=[]
    checksum=0
    positions=0
    base=0
    for h,stride,box,classes in heads:
        # Stable score ties follow tile traversal, not row-major anchor order.
        for ty in range(h//4):
            for tx in range(h//4):
                for point in range(16):
                    y,x=ty*4+point//4,tx*4+point%4
                    scores=[sigmoid[classes[tile(y,x,c,h,h)]] for c in range(80)]
                    score=max(scores)
                    cls=scores.index(score)
                    distances=[]
                    for side in range(4):
                        bins=[signed(box[tile(y,x,side*16+i,h,h)]) for i in range(16)]
                        maximum=max(bins)
                        weights=[exponents[maximum-v] for v in bins]
                        distances.append((sum(i*v for i,v in enumerate(weights))<<8)//sum(weights))
                    cx,cy=(x*stride+stride//2)*256,(y*stride+stride//2)*256
                    coords=[cx-distances[0]*stride,cy-distances[1]*stride,
                            cx+distances[2]*stride,cy+distances[3]*stride]
                    checksum^=(sum(coords)+score+cls)&0xffffffff
                    positions+=1
                    if score>=26214:
                        coords=[max(0,min(640,v//256)) for v in coords]
                        candidates.append(dict(zip(['x1','y1','x2','y2','score','cls','anchor'],
                                                   coords+[score,cls,base+y*h+x])))
        base+=h*h
    top=sorted(candidates,key=lambda row:-row['score'])[:300]
    suppressed=set()
    kept=[]
    pairs=0
    signature=0x811c9dc5
    for i,a in enumerate(top):
        if i in suppressed:
            continue
        kept.append(a)
        signature=((signature^a['anchor'])*0x01000193)&0xffffffff
        aa=(a['x2']-a['x1'])*(a['y2']-a['y1'])
        for j in range(i+1,len(top)):
            b=top[j]
            if j in suppressed or a['cls']!=b['cls']:
                continue
            pairs+=1
            bb=(b['x2']-b['x1'])*(b['y2']-b['y1'])
            intersection=max(0,min(a['x2'],b['x2'])-max(a['x1'],b['x1']))*max(0,min(a['y2'],b['y2'])-max(a['y1'],b['y1']))
            union=aa+bb-intersection
            if union>0 and intersection*100>union*45:
                suppressed.add(j)
    return dict(positions=positions,candidates=len(candidates),pre_nms=len(top),
                kept=len(kept),pairs=pairs,signature=signature,checksum=checksum,detections=kept[:64])


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output',type=Path)
    args=parser.parse_args()
    target=args.output/'POST_REFERENCE.json'
    assert not target.exists(), 'Never overwrite a post oracle'
    graph=read(DATA/'connected_graph.json')['ops']
    exp=[int(v,16) for v in (ROMS/'cy_exp.mem').read_text().split()]
    sigmoid=[int(v,16) for v in (ROMS/'cy_sigmoid.mem').read_text().split()]
    original=(DATA/'connected_reference.bin').read_bytes()

    def heads(colorbar):
        result=[]
        for h,stride,bi,ci in [(80,8,58,61),(40,16,64,67),(20,32,70,73)]:
            values=[]
            for i in [bi,ci]:
                op=graph[i]
                value=(args.output/('op%d_act.bin'%i)).read_bytes() if colorbar else original[op['gold_offset']:op['gold_offset']+op['bytes']]
                assert len(value)==op['bytes']
                values.append(value)
            result.append((h,stride,*values))
        return result

    checked=evaluate(heads(False),exp,sigmoid)
    assert checked==read(DATA/'connected_post_reference.json'), 'Original independent post mismatch; do not create new oracle'
    colored=evaluate(heads(True),exp,sigmoid)
    row=dict(status='PASS_FROZEN_POST_ALL_FIELDS_AND_NEW_COLORBAR_ORACLE_NOT_BOARD',
        original=checked,colorbar=colored,
        source_sha256={str(p):sha(p) for p in [Path(__file__),ROMS/'cy_exp.mem',ROMS/'cy_sigmoid.mem',DATA/'connected_post_reference.json']})
    target.write_text(json.dumps(row,indent=2)+'\n','utf-8')
    print(json.dumps(dict(status=row['status'],colorbar=colored),indent=2))


if __name__=='__main__':
    main()
