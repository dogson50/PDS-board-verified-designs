"""Static INT8 planning estimate from pinned Darknet YOLOv3-tiny cfg.

Counts dense convolution MACs (one multiply-add = one MAC), folded INT8
weights/INT32 bias and materialized live INT8 tensors. Excludes scratch,
alignment, DMA buffers and postprocessing. No accuracy/runtime claim.
"""
import argparse
import configparser
import hashlib
import json
import math
from pathlib import Path


def analyze(path, size):
    source = path.read_text()
    # ConfigParser handles key/value syntax; index the repeated layer sections.
    lines, index = [], 0
    for line in source.splitlines():
        if line.startswith('['):
            line = '[%d:%s' % (index, line[1:])
            index += 1
        lines.append(line)
    config = configparser.ConfigParser()
    config.read_string('\n'.join(lines))
    layers = []
    shapes = {-1: [size, size, 3]}
    for i, section in enumerate(list(config)[2:]):
        p = config[section]
        kind = section.split(':')[1]
        inputs = [i - 1]
        h, w, channels = shapes[i - 1]
        weights, biases, macs = 0, 0, 0
        if kind == 'convolutional':
            stride, kernel, filters = int(p['stride']), int(p['size']), int(p['filters'])
            h, w = math.ceil(h / stride), math.ceil(w / stride)
            weights = filters * channels * kernel * kernel
            biases = filters * 4
            macs = h * w * weights
            channels = filters
        elif kind == 'maxpool':
            h, w = math.ceil(h / int(p['stride'])), math.ceil(w / int(p['stride']))
        elif kind == 'upsample':
            h, w = h * int(p['stride']), w * int(p['stride'])
        elif kind == 'route':
            inputs = [int(n) if int(n) >= 0 else i + int(n) for n in p['layers'].split(',')]
            h, w = shapes[inputs[0]][:2]
            assert all(shapes[j][:2] == [h, w] for j in inputs)
            channels = sum(shapes[j][2] for j in inputs)
        elif kind != 'yolo':
            raise ValueError(kind)
        shapes[i] = [h, w, channels]
        layers.append(dict(index=i, op=kind, inputs=inputs, shape=shapes[i],
                           int8_weights=weights, int32_bias_bytes=biases, macs=macs))
    last_use = {i: i for i in shapes}
    for layer in layers:
        for j in layer['inputs']:
            last_use[j] = max(last_use[j], layer['index'])
        if layer['op'] == 'yolo':
            last_use[layer['index']] = len(layers)
    peak = max(sum(math.prod(shape) for j, shape in shapes.items()
                   if j <= i and last_use[j] >= i) for i in range(len(layers)))
    return dict(candidate='YOLOv3-tiny', input=[size, size, 3], classes=80,
                cfg_sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
                dense_macs=sum(l['macs'] for l in layers),
                int8_weight_bytes=sum(l['int8_weights'] for l in layers),
                folded_int32_bias_bytes=sum(l['int32_bias_bytes'] for l in layers),
                peak_materialized_int8_live_bytes=peak, layers=layers)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(__doc__)
    parser.add_argument('--cfg', type=Path, required=True)
    parser.add_argument('--size', type=int, default=160)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    assert args.size > 0 and args.size % 32 == 0
    result = analyze(args.cfg, args.size)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps({k: v for k, v in result.items() if k != 'layers'}, indent=2))
