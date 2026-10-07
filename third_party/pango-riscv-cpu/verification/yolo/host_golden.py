"""Pinned Darknet -> folded FP32 ONNX -> calibrated QDQ INT8 host reference."""
import argparse
import configparser
import hashlib
import json
from pathlib import Path

import numpy as np
import onnx
from onnx import helper as h, numpy_helper as nh, TensorProto as T
import onnxruntime as ort
from onnxruntime.quantization import CalibrationDataReader, quantize_static, QuantFormat, QuantType, CalibrationMethod
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / '.build/yolo'
SOURCE = ROOT / '.build/darknet'
SIZE = 320
WEIGHTS_SHA = 'dccea06f59b781ec1234ddf8d1e94b9519a97f4245748a7d4db75d5b7080a42c'
IMAGE_SHA = {
    'dog.jpg': '5a9522051c3cec2bbd2f6323fccba32e8fbf3ddcc2b3e2fd46b04c720bc6f866',
    'person.jpg': 'cdcbab947e46110fc2b77784ac54ddbbab2640f1e44cb5e91fc8984a9793a7d1',
    'horses.jpg': 'c8f0a677a1356569e2ce71d2fa88c1030c0ae57ecf5e14170e02d9a86a20dcb4',
}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def blocks():
    config = configparser.ConfigParser()
    lines, number = [], 0
    for line in (SOURCE / 'cfg/yolov3-tiny.cfg').read_text().splitlines():
        if line.startswith('['):
            line = '[%d:%s' % (number, line[1:])
            number += 1
        lines.append(line)
    config.read_string('\n'.join(lines))
    return [(s.split(':')[1], config[s]) for s in list(config)[2:]]


def export():
    path = OUT / 'yolov3-tiny.weights'
    assert sha(path) == WEIGHTS_SHA
    raw = path.read_bytes()
    assert np.frombuffer(raw[:12], '<i4').tolist() == [0, 2, 0]
    values = np.frombuffer(raw[20:], '<f4')
    cursor = 0

    def take(n):
        nonlocal cursor
        result = values[cursor:cursor+n].copy()
        assert result.size == n
        cursor += n
        return result

    nodes, init, names, shapes, heads, layer_report = [], [], {-1: 'input'}, {-1: [1,3,SIZE,SIZE]}, [], []

    def constant(name, value):
        init.append(nh.from_array(value, name))
        return name

    for i, (kind, p) in enumerate(blocks()):
        src, dst = names[i-1], 'layer_%d' % i
        shape = list(shapes[i-1])
        inputs = [i-1]
        weight_bytes = 0
        if kind == 'convolutional':
            f, k, stride = int(p['filters']), int(p['size']), int(p['stride'])
            bias = take(f)
            if p.get('batch_normalize') == '1':
                gamma, mean, var = take(f), take(f), take(f)
                # Match Darknet normalize_cpu: sqrt(var) + 1e-6, not sqrt(var+eps).
                factor = gamma / (np.sqrt(var) + np.float32(1e-6))
                bias = bias - mean * factor
            else:
                factor = np.ones(f, dtype=np.float32)
            w = take(f * shape[1] * k * k).reshape(f, shape[1], k, k)
            weight_bytes = w.size
            w *= factor[:,None,None,None]
            conv = dst + '_conv' if p['activation'] == 'leaky' else dst
            nodes.append(h.make_node('Conv', [src, constant(dst+'_w',w), constant(dst+'_b',bias)], [conv],
                                     name=dst+'_Conv', pads=[k//2]*4, strides=[stride]*2, kernel_shape=[k]*2))
            if p['activation'] == 'leaky':
                nodes.append(h.make_node('LeakyRelu',[conv],[dst],name=dst+'_Leaky',alpha=0.1))
            else:
                assert p['activation'] == 'linear'
            shape = [1,f,shape[2]//stride,shape[3]//stride]
        elif kind == 'maxpool':
            stride, k = int(p['stride']), int(p['size'])
            nodes.append(h.make_node('MaxPool',[src],[dst],name=dst,kernel_shape=[k,k],strides=[stride,stride],
                                     pads=[0,0,1,1] if stride == 1 else [0,0,0,0]))
            shape[2:] = [v//stride for v in shape[2:]]
        elif kind == 'route':
            inputs = [int(n) if int(n)>=0 else i+int(n) for n in p['layers'].split(',')]
            shape = list(shapes[inputs[0]])
            shape[1] = sum(shapes[j][1] for j in inputs)
            if len(inputs) == 1:
                nodes.append(h.make_node('Identity',[names[inputs[0]]],[dst],name=dst))
            else:
                nodes.append(h.make_node('Concat',[names[j] for j in inputs],[dst],name=dst,axis=1))
        elif kind == 'upsample':
            scale = int(p['stride'])
            nodes.append(h.make_node('Resize',[src,'',constant(dst+'_scale',np.array([1,1,scale,scale],dtype=np.float32))],
                                     [dst],name=dst,mode='nearest',coordinate_transformation_mode='asymmetric',nearest_mode='floor'))
            shape[2:] = [v*scale for v in shape[2:]]
        elif kind == 'yolo':
            nodes.append(h.make_node('Identity',[src],[dst],name=dst))
            heads.append(dst)
        else:
            raise ValueError(kind)
        names[i], shapes[i] = dst, shape
        layer_report.append(dict(index=i,operator=kind,shape=shape,inputs=inputs,int8_weight_bytes=weight_bytes,
                                 macs=int(shape[2]*shape[3]*weight_bytes),
                                 min_int8_read_bytes=sum(int(np.prod(shapes[j])) for j in inputs)+weight_bytes,
                                 min_int8_write_bytes=int(np.prod(shape))))
    assert cursor == len(values), (cursor,len(values))
    graph = h.make_graph(nodes,'yolov3-tiny-320',[h.make_tensor_value_info('input',T.FLOAT,[1,3,SIZE,SIZE])],
                         [h.make_tensor_value_info(n,T.FLOAT,shapes[next(i for i in names if names[i]==n)]) for n in heads],init,
                         value_info=[h.make_tensor_value_info(names[i],T.FLOAT,s) for i,s in shapes.items() if i>=0 and names[i] not in heads])
    model = h.make_model(graph,opset_imports=[h.make_opsetid('',13)],ir_version=9,producer_name='pango-riscv-preboard')
    onnx.checker.check_model(model)
    onnx.save(model,OUT/'fp32.onnx')
    last_use={i:i for i in shapes}
    for row in layer_report:
        for src in row['inputs']: last_use[src]=max(last_use[src],row['index'])
        if row['operator']=='yolo': last_use[row['index']]=len(layer_report)
    for row in layer_report:
        row['lifetime']=[row['index'],last_use[row['index']]]
        row['live_int8_bytes']=sum(int(np.prod(shape)) for j,shape in shapes.items()
                                   if j<=row['index'] and last_use[j]>=row['index'])
    (OUT/'layers.json').write_text(json.dumps(layer_report,indent=2)+'\n')


def deployment_manifest():
    model=onnx.load(OUT/'int8.onnx')
    init={t.name:nh.to_array(t) for t in model.graph.initializer}
    layers=json.loads((OUT/'layers.json').read_text())
    weights=bytearray()
    for row in layers:
        i=row['index']
        if row['operator']=='convolutional':
            values=init['layer_%d_w_quantized'%i]
            assert values.dtype==np.int8
            while len(weights)%32: weights.append(0)
            row['packed_weight_offset']=len(weights)
            row['packed_weight_layout']='OHWI'
            weights.extend(values.transpose(0,2,3,1).tobytes())
    (OUT/'weights-ohwi.bin').write_bytes(weights)
    quant={n:v.tolist() for n,v in init.items() if n.endswith('_scale') or n.endswith('_zero_point')}
    report=dict(input_size=SIZE,layers=layers,quantization=quant,
                packed_weight_bytes=len(weights),packed_weight_sha256=hashlib.sha256(weights).hexdigest(),
                peak_planned_int8_live_bytes=max(row['live_int8_bytes'] for row in layers),
                min_planned_ddr_bytes_per_frame=sum(row['min_int8_read_bytes']+row['min_int8_write_bytes'] for row in layers),
                top_mac_layers=[r['index'] for r in sorted(layers,key=lambda r:-r['macs'])[:5]],
                top_min_traffic_layers=[r['index'] for r in sorted(layers,key=lambda r:-(r['min_int8_read_bytes']+r['min_int8_write_bytes']))[:5]])
    (OUT/'deployment.json').write_text(json.dumps(report,indent=2)+'\n')


def image_input(name):
    path = SOURCE/'data'/name
    assert sha(path) == IMAGE_SHA[name]
    image = Image.open(path).convert('RGB')
    width,height = image.size
    scale = min(SIZE/width,SIZE/height)
    nw,nhh = int(width*scale),int(height*scale)
    pad = ((SIZE-nw)//2,(SIZE-nhh)//2)
    frame = Image.new('RGB',(SIZE,SIZE),(128,128,128))
    frame.paste(image.resize((nw,nhh),Image.Resampling.BILINEAR),pad)
    tensor = np.asarray(frame,dtype=np.float32).transpose(2,0,1)[None]/np.float32(255)
    return tensor,(width,height,nw/width,nhh/height,pad)


class Calibration(CalibrationDataReader):
    def __init__(self):
        self.data = iter([{'input':image_input(name)[0]} for name in IMAGE_SHA])
    def get_next(self):
        return next(self.data,None)


def session(path):
    options=ort.SessionOptions()
    options.intra_op_num_threads=options.inter_op_num_threads=1
    return ort.InferenceSession(str(path),sess_options=options,providers=['CPUExecutionProvider'])


def detections(heads, geometry):
    width,height,sx,sy,(px,py)=geometry
    anchors=np.array([[10,14],[23,27],[37,58],[81,82],[135,169],[344,319]],dtype=np.float32)
    candidates=[]
    sigmoid=lambda x: 1/(1+np.exp(-np.clip(x,-80,80)))
    for head,mask in zip(heads,[[3,4,5],[0,1,2]]):
        grid=head.shape[2]
        pred=head.reshape(3,85,grid,grid).transpose(0,2,3,1)
        for a in range(3):
            scores=sigmoid(pred[a,:,:,4,None])*sigmoid(pred[a,:,:,5:])
            yy,xx,cc=np.where(scores >= 0.25)
            for y,x,c in zip(yy,xx,cc):
                cx=(x+sigmoid(pred[a,y,x,0]))*SIZE/grid
                cy=(y+sigmoid(pred[a,y,x,1]))*SIZE/grid
                bw,bh=np.exp(np.clip(pred[a,y,x,2:4],-20,20))*anchors[mask[a]]
                box=[max(0,(cx-bw/2-px)/sx),max(0,(cy-bh/2-py)/sy),
                     min(width,(cx+bw/2-px)/sx),min(height,(cy+bh/2-py)/sy)]
                candidates.append((int(c),float(scores[y,x,c]),box))
    selected=[]
    for candidate in sorted(candidates,key=lambda v:-v[1]):
        c,score,box=candidate
        keep=True
        for old_c,_,old in selected:
            if c != old_c: continue
            inter=max(0,min(box[2],old[2])-max(box[0],old[0]))*max(0,min(box[3],old[3])-max(box[1],old[1]))
            area=(box[2]-box[0])*(box[3]-box[1])+(old[2]-old[0])*(old[3]-old[1])-inter
            if area>0 and inter/area>0.45: keep=False; break
        if keep: selected.append(candidate)
    return [dict(class_id=c,score=round(s,5),box_xyxy=[round(float(v),3) for v in b]) for c,s,b in selected]


def main():
    parser=argparse.ArgumentParser(__doc__)
    parser.add_argument('--expected',type=Path)
    args=parser.parse_args()
    OUT.mkdir(parents=True,exist_ok=True)
    export()
    quantize_static(str(OUT/'fp32.onnx'),str(OUT/'int8.onnx'),Calibration(),quant_format=QuantFormat.QDQ,
                    per_channel=True,activation_type=QuantType.QInt8,weight_type=QuantType.QInt8,
                    calibrate_method=CalibrationMethod.MinMax,op_types_to_quantize=['Conv'],
                    extra_options={'ActivationSymmetric':True,'WeightSymmetric':True})
    deployment_manifest()
    fp,qp=session(OUT/'fp32.onnx'),session(OUT/'int8.onnx')
    report=dict(input_size=SIZE,weights_sha256=WEIGHTS_SHA,fp32_model_bytes=(OUT/'fp32.onnx').stat().st_size,
                int8_model_bytes=(OUT/'int8.onnx').stat().st_size,images={})
    for name in IMAGE_SHA:
        tensor,geometry=image_input(name)
        f=fp.run(None,{'input':tensor}); q=qp.run(None,{'input':tensor})
        np.save(OUT/(name+'.input.npy'),tensor)
        for index,value in enumerate(f): np.save(OUT/('%s.fp32-head%d.npy'%(name,index)),value)
        report['images'][name]=dict(sha256=IMAGE_SHA[name],fp32=detections(f,geometry),int8=detections(q,geometry),
                                   head_max_abs_error=[float(np.max(np.abs(a-b))) for a,b in zip(f,q)])
        assert report['images'][name]['fp32'] and report['images'][name]['int8'], 'Empty detections: '+name
    (OUT/'host-reference.json').write_text(json.dumps(report,indent=2)+'\n')
    if args.expected:
        old=json.loads(args.expected.read_text())
        for name in IMAGE_SHA:
            for kind in ['fp32','int8']:
                a,b=report['images'][name][kind],old['images'][name][kind]
                assert len(a)==len(b),(name,kind)
                for new,ref in zip(a,b):
                    assert new['class_id']==ref['class_id'] and abs(new['score']-ref['score'])<0.0001
                    assert max(abs(x-y) for x,y in zip(new['box_xyxy'],ref['box_xyxy']))<0.05
    print(json.dumps(report,indent=2))
    print('YOLO_HOST_INT8_GOLDEN_PASS')


if __name__=='__main__': main()
