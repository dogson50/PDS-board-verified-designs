"""Offline stimulus and strict per-frame gates; no serial/network access on import."""
import hashlib
import importlib.util
from pathlib import Path
import struct
import zlib

HERE = Path(__file__).resolve().parent
COLORS565 = (0, 0xffff, 0xf800, 0x07e0, 0x001f, 0xffe0, 0x07ff, 0xf81f)
PIXELS = 1280 * 720
BIT_SHA = '39f00f93593ebde974316a585573b2cc1737592247355489450527edae13f32b'


def decoder():
    spec = importlib.util.spec_from_file_location('v3_decoder', HERE / 'video_diag_decode.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def frame565(phase):
    if phase not in range(3):
        raise ValueError('Only three frozen input phases')
    line = b''.join(struct.pack('>H', COLORS565[(bar + phase) % 8]) * 160 for bar in range(8))
    return line * 720


def expanded_words(phase):
    raw = frame565(phase)
    output = bytearray(PIXELS * 4)
    for i, (v,) in enumerate(struct.iter_unpack('>H', raw)):
        r, g, b = (v >> 11) & 31, (v >> 5) & 63, v & 31
        r, g, b = (r << 3) | (r >> 2), (g << 2) | (g >> 4), (b << 3) | (b >> 2)
        struct.pack_into('<I', output, i * 4, (r << 16) | (g << 8) | b)
    return bytes(output)


def input_contract():
    return [dict(frame_id=i, phase=i, rgb565_bytes=len(frame565(i)),
                 input_sha256=hashlib.sha256(frame565(i)).hexdigest(),
                 expanded_crc32='%08x' % zlib.crc32(expanded_words(i))) for i in range(3)]


def committed_frame(before, after, frame_id, bank, sequence):
    if bank not in range(3) or frame_id not in range(3):
        raise ValueError('Unexpected frame/bank')
    chain = decoder().compare(before, after)
    d, w = chain['counter_delta'], after['words']
    if not chain['complete_counter_chain']:
        raise ValueError('Incomplete or faulty real counter chain')
    if (d['a00.frame_start'] != 1 or d['a00.parser_packets'] != 1317 or
            d['a00.parser_pixels'] != PIXELS or d['b00.w0_descriptors'] != 1440 or
            d['b00.abort_ack'] != 0 or w[0xa4c] != frame_id or
            (w[0xb38] >> 8) & 255 != bank or w[0xb38] & 4 or
            w[0xc1c] != sequence or not w[0xc20] & 0x40):
        raise ValueError('Frame identity, geometry, bank or drain mismatch')
    return chain


def stable_display(before, after, sequence):
    # Both endpoints already observe the new descriptor. A full frame of takes
    # between them therefore cannot be attributed to the previous descriptor.
    chain = decoder().compare(before, after)
    d = chain['counter_delta']
    if (chain['fault_deltas'] or before['words'][0xc1c] != sequence or
            after['words'][0xc1c] != sequence or
            not before['words'][0xc20] & 0x40 or not after['words'][0xc20] & 0x40 or
            d['c00.r0_take'] < PIXELS or d['c00.r0_first_take'] < 1 or
            any(d[k] for k in ['b00.clean_commit', 'b00.w0_native_beats',
                              'b00.w0_axi_aw', 'b00.w0_axi_b'])):
        raise ValueError('No complete R0 interval on stable committed descriptor')
    return chain
