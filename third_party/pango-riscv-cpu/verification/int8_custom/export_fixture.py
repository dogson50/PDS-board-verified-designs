"""Export the official micro_speech FC input/weights and independent logits."""
import hashlib
import math
from pathlib import Path
import numpy as np
import tflite
from ai_edge_litert.interpreter import Interpreter, OpResolverType

root = Path(__file__).resolve().parents[2]
raw = (root / '.build/tflite-micro/tensorflow/lite/micro/examples/micro_speech/models/micro_speech_quantized.tflite').read_bytes()
assert hashlib.sha256(raw).hexdigest() == '09e5e2a9dfb2d8ed78802bf18ce297bff54281a66ca18e0c23d69ca14f822a83'
model = tflite.Model.GetRootAsModel(raw, 0)
graph = model.Subgraphs(0)
runtime = Interpreter(model_content=raw, experimental_op_resolver_type=OpResolverType.BUILTIN_REF,
                      experimental_preserve_all_tensors=True, num_threads=1)
runtime.allocate_tensors()
runtime.set_tensor(3, ((np.arange(1960)*37+11)%256-128).astype('int8').reshape(1,1960))
runtime.invoke()
weights = np.frombuffer(bytes(model.Buffers(graph.Tensors(7).Buffer()).DataAsNumpy()), dtype='int8').reshape(4,4000)
bias = np.frombuffer(bytes(model.Buffers(graph.Tensors(1).Buffer()).DataAsNumpy()), dtype='<i4')
sc = lambda i: graph.Tensors(i).Quantization().Scale(0)
q, shift = math.frexp(sc(2)*sc(7)/sc(6))
mult = int(math.floor(q*(1<<31)+0.5))
lines = ['// Generated official-model fixture; do not commit.', '#include <stdint.h>']
for name, dtype, values in [
        ('fc_input','int8_t',runtime.get_tensor(2).reshape(-1)),
        ('fc_weights','int8_t',weights.reshape(-1)),
        ('fc_bias','int32_t',bias.astype('int64')+128*weights.astype('int64').sum(axis=1)),
        ('fc_expected','int8_t',runtime.get_tensor(6).reshape(-1)),
        ('fc_quant','int32_t',[mult,shift])]:
    lines.append('static const %s %s[] __attribute__((aligned(4))) = {' % (dtype,name))
    for i in range(0,len(values),24):
        lines.append(','.join(str(int(x)) for x in values[i:i+24])+',')
    lines.append('};')
out = root / '.build/int8-custom'
out.mkdir(parents=True,exist_ok=True)
(out / 'fc_fixture.h').write_text('\n'.join(lines)+'\n')
print('DOT4_OFFICIAL_FC_FIXTURE_PASS',runtime.get_tensor(6).tolist())
