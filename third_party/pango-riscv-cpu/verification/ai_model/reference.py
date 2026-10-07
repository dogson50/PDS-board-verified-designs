#!/usr/bin/env python3
"""Independent reference for operator_graph_smoke.c."""

INPUT_ROWS = 49
INPUT_COLS = 40
CHANNELS = 4
OUT_ROWS = 24
OUT_COLS = 19

data = [((row * 3 + col * 5) % 17) - 8
        for row in range(INPUT_ROWS) for col in range(INPUT_COLS)]
conv_weights = [
    [-4, -2, 0, -1, 1, 3, 2, 4, -3],
    [1, 3, -4, 4, -2, 0, -3, 2, 4],
    [-2, 0, 2, 4, -3, -1, 1, 3, -4],
    [3, -4, 2, -1, 4, -2, 0, -3, 1],
]
conv_bias = [1, -2, 3, -1]
fc_weights = [[-5, -2, 1, 4], [2, 5, -3, 0],
              [-1, 2, 5, -4], [4, -3, 0, 3]]
fc_bias = [-2, -1, 0, 1]

conv = [0] * (OUT_ROWS * OUT_COLS * CHANNELS)
for row in range(OUT_ROWS):
    for col in range(OUT_COLS):
        for channel in range(CHANNELS):
            acc = conv_bias[channel]
            for kr in range(3):
                for kc in range(3):
                    acc += (data[(row * 2 + kr) * INPUT_COLS + col * 2 + kc] *
                            conv_weights[channel][kr * 3 + kc])
            conv[(row * OUT_COLS + col) * CHANNELS + channel] = max(0, min(127, acc))

pooled = [sum(conv[(row * OUT_COLS + col) * CHANNELS + channel]
              for row in range(OUT_ROWS) for col in range(OUT_COLS)) //
          (OUT_ROWS * OUT_COLS) for channel in range(CHANNELS)]
logits = [fc_bias[cls] + sum(pooled[channel] * fc_weights[cls][channel]
                             for channel in range(CHANNELS))
          for cls in range(4)]
best_class = max(range(4), key=lambda cls: logits[cls])
checksum = sum(logits) + best_class

print(f"pooled={pooled}")
print(f"logits={logits}")
print(f"class={best_class} checksum={checksum}")
assert best_class == 1
assert checksum == 133
