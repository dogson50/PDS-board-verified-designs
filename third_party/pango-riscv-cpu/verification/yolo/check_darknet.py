"""Cross-check ONNX export against the original Darknet C implementation."""
import ctypes as c
import json
from pathlib import Path
import numpy as np
from host_golden import ROOT, OUT, SOURCE, IMAGE_SHA

cfg=(SOURCE/'cfg/yolov3-tiny.cfg').read_text().replace('width=416','width=320').replace('height=416','height=320')
(OUT/'reference.cfg').write_text(cfg)
lib=c.CDLL(str(OUT/'darknet_reference.so'))
lib.reference_open.argtypes=[c.c_char_p,c.c_char_p]
lib.reference_open.restype=c.c_void_p
ptr=c.POINTER(c.c_float)
lib.reference_predict.argtypes=[c.c_void_p,ptr,ptr,ptr]
net=lib.reference_open(str(OUT/'reference.cfg').encode(),str(OUT/'yolov3-tiny.weights').encode())
report={}
for name in IMAGE_SHA:
    x=np.ascontiguousarray(np.load(OUT/(name+'.input.npy')))
    heads=[np.empty((1,255,10,10),dtype='float32'),np.empty((1,255,20,20),dtype='float32')]
    lib.reference_predict(net,x.ctypes.data_as(ptr),*[a.ctypes.data_as(ptr) for a in heads])
    errors=[float(np.max(np.abs(value-np.load(OUT/('%s.fp32-head%d.npy'%(name,i)))))) for i,value in enumerate(heads)]
    assert max(errors)<0.005,(name,errors)
    report[name]=errors
(OUT/'darknet-crosscheck.json').write_text(json.dumps(report,indent=2)+'\n')
print('YOLO_DARKNET_CROSSCHECK_PASS',report)
