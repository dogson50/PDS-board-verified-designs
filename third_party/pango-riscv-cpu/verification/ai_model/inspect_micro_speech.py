"""Inspect the pinned official FlatBuffer and run deterministic LiteRT reference.

Install requirements-model.txt into .build/model-python, then set PYTHONPATH.
Outputs are evidence for feature-tensor inference, not audio recognition accuracy.
"""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
import tflite
from ai_edge_litert.interpreter import Interpreter, OpResolverType


def inspect(model_path):
    data = model_path.read_bytes()
    model = tflite.Model.GetRootAsModel(data, 0)
    graph = model.Subgraphs(0)
    types = {v: k for k, v in vars(tflite.TensorType).items() if isinstance(v, int)}
    op_names = {v: k for k, v in vars(tflite.BuiltinOperator).items() if isinstance(v, int)}
    tensors = []
    for i in range(graph.TensorsLength()):
        t = graph.Tensors(i)
        q = t.Quantization()
        tensors.append(dict(index=i, name=t.Name().decode(), shape=t.ShapeAsNumpy().tolist(),
                            dtype=types[t.Type()], buffer=t.Buffer(),
                            constant_bytes=model.Buffers(t.Buffer()).DataLength(),
                            scale=q.ScaleAsNumpy().tolist() if q and q.ScaleLength() else [],
                            zero_point=q.ZeroPointAsNumpy().tolist() if q and q.ZeroPointLength() else [],
                            quantized_dimension=q.QuantizedDimension() if q else 0))
    operators = []
    for i in range(graph.OperatorsLength()):
        op = graph.Operators(i)
        code = model.OperatorCodes(op.OpcodeIndex())
        operators.append(dict(index=i, op=op_names[code.BuiltinCode()], version=code.Version(),
                              inputs=op.InputsAsNumpy().tolist(), outputs=op.OutputsAsNumpy().tolist()))
    interpreter = Interpreter(model_content=data, num_threads=1,
                              experimental_op_resolver_type=OpResolverType.BUILTIN_REF,
                              experimental_preserve_all_tensors=True)
    interpreter.allocate_tensors()
    inp = interpreter.get_input_details()[0]
    out = interpreter.get_output_details()[0]
    count = int(np.prod(inp['shape']))
    fixtures = []
    for name, values in [
            ('zero_point', np.full(count, inp['quantization'][1], dtype=np.int8)),
            ('zero', np.zeros(count, dtype=np.int8)),
            ('ramp', ((np.arange(count) * 37 + 11) % 256 - 128).astype(np.int8))]:
        interpreter.set_tensor(inp['index'], values.reshape(inp['shape']))
        interpreter.invoke()
        result = interpreter.get_tensor(out['index']).reshape(-1).tolist()
        intermediate = {}
        for op in operators:
            for index in op['outputs']:
                value = interpreter.get_tensor(index)
                intermediate[str(index)] = dict(sha256=hashlib.sha256(value.tobytes()).hexdigest(),
                                                sum=int(value.astype(np.int64).sum()))
                if value.size <= 16:
                    intermediate[str(index)]['values'] = value.reshape(-1).tolist()
        fixtures.append(dict(name=name, input_sha256=hashlib.sha256(values.tobytes()).hexdigest(),
                             output=result, predicted_class=int(np.argmax(result)),
                             intermediates=intermediate))
    return dict(model_sha256=hashlib.sha256(data).hexdigest(), model_bytes=len(data),
                schema_version=model.Version(), tensors=tensors, operators=operators,
                input_indices=graph.InputsAsNumpy().tolist(), output_indices=graph.OutputsAsNumpy().tolist(),
                fixtures=fixtures)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(__doc__)
    parser.add_argument('--model', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--expected', type=Path)
    args = parser.parse_args()
    report = inspect(args.model)
    if args.expected:
        assert report == json.loads(args.expected.read_text()), 'Official model reference changed'
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2) + '\n')
    print('MICRO_SPEECH_HOST_REFERENCE_PASS bytes=%d sha256=%s' %
          (report['model_bytes'], report['model_sha256']))
    for fixture in report['fixtures']:
        print(fixture['name'], fixture['output'], fixture['intermediates'])
