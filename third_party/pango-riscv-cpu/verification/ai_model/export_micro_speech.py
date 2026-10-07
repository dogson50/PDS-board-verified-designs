"""Export pinned model constants and independent LiteRT expected tensors."""
import argparse
import hashlib
import math
from pathlib import Path

import numpy as np
import tflite
from ai_edge_litert.interpreter import Interpreter, OpResolverType

MODEL_SHA256 = '09e5e2a9dfb2d8ed78802bf18ce297bff54281a66ca18e0c23d69ca14f822a83'


def multiplier(value):
    fraction, shift = math.frexp(value)
    quantized = int(math.floor(fraction * (1 << 31) + 0.5))
    if quantized == 1 << 31:
        quantized //= 2
        shift += 1
    return quantized, shift


def fnv(data):
    value = 2166136261
    for byte in data:
        value = ((value ^ byte) * 16777619) & 0xffffffff
    return value


def export(model_path, output):
    data = model_path.read_bytes()
    assert hashlib.sha256(data).hexdigest() == MODEL_SHA256
    model = tflite.Model.GetRootAsModel(data, 0)
    graph = model.Subgraphs(0)
    lines = ['// Generated from pinned official model; do not edit.', '#include <stdint.h>']

    def array(name, dtype, values):
        values = list(values)
        lines.append('static const %s %s[%d] = {' % (dtype, name, len(values)))
        for offset in range(0, len(values), 24):
            lines.append('    ' + ','.join(str(int(x)) for x in values[offset:offset+24]) + ',')
        lines.append('};')

    for index, name, dtype in [(8, 'dw_weights', 'int8_t'), (7, 'fc_weights', 'int8_t'),
                              (0, 'dw_bias', 'int32_t'), (1, 'fc_bias', 'int32_t')]:
        tensor = graph.Tensors(index)
        raw = bytes(model.Buffers(tensor.Buffer()).DataAsNumpy())
        array(name, dtype, np.frombuffer(raw, dtype='<i4' if dtype == 'int32_t' else 'i1'))
    scale = lambda i: graph.Tensors(i).Quantization().Scale(0)
    params = [multiplier(scale(4) * graph.Tensors(8).Quantization().Scale(i) / scale(2))
              for i in range(8)]
    array('dw_multiplier', 'int32_t', [p[0] for p in params])
    array('dw_shift', 'int32_t', [p[1] for p in params])
    array('fc_quant', 'int32_t', multiplier(scale(2) * scale(7) / scale(6)))
    sm = multiplier(min(scale(6) * (1 << 26), (1 << 31) - 1.0))
    array('sm_quant', 'int32_t', [*sm, -int(math.floor(31 * (1 << 26) / (1 << sm[1])))])
    for i, kind in [(1, tflite.DepthwiseConv2DOptions), (2, tflite.FullyConnectedOptions),
                    (3, tflite.SoftmaxOptions)]:
        table = graph.Operators(i).BuiltinOptions()
        opts = kind()
        opts.Init(table.Bytes, table.Pos)
        if i == 1:
            assert (opts.Padding(), opts.StrideW(), opts.StrideH(), opts.DepthMultiplier(),
                    opts.DilationWFactor(), opts.DilationHFactor(), opts.FusedActivationFunction()) == (0, 2, 2, 8, 1, 1, 1)
        elif i == 2:
            assert opts.FusedActivationFunction() == 0
        else:
            assert opts.Beta() == 1.0

    runtime = Interpreter(model_content=data, num_threads=1,
                          experimental_op_resolver_type=OpResolverType.BUILTIN_REF,
                          experimental_preserve_all_tensors=True)
    runtime.allocate_tensors()
    hashes, logits, outputs = [], [], []
    for values in [np.full(1960, -128, dtype=np.int8), np.zeros(1960, dtype=np.int8),
                   ((np.arange(1960) * 37 + 11) % 256 - 128).astype(np.int8)]:
        runtime.set_tensor(3, values.reshape(1, 1960))
        runtime.invoke()
        hashes.append(fnv(runtime.get_tensor(2).tobytes()))
        logits.extend(runtime.get_tensor(6).reshape(-1))
        outputs.extend(runtime.get_tensor(9).reshape(-1))
    array('expected_dw_hash', 'uint32_t', hashes)
    array('expected_logits', 'int8_t', logits)
    array('expected_output', 'int8_t', outputs)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text('\n'.join(lines) + '\n')
    print('MICRO_SPEECH_EXPORT_PASS', MODEL_SHA256)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(__doc__)
    parser.add_argument('--model', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    export(args.model, args.output)
