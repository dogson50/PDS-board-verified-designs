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


def live_input_chain(before, after, frame_id, recovered_restart=False):
    chain = decoder().compare(before, after, allow_saturated_r0=True)
    d, w = chain['counter_delta'], after['words']
    # Packet-0 explicitly reports the previous incomplete parser frame once,
    # even when W0 has already acknowledged its abort and released the slot.
    if (recovered_restart and chain['fault_deltas'] == {'a00.frame_bad': 1} and
            d['a00.frame_start'] == 1 and d['a00.abort_requests'] == d['b00.abort_ack'] == 0 and
            w[0xa4c] == frame_id):
        chain['raw_fault_deltas'] = chain['fault_deltas']
        chain['fault_deltas'] = {}
        chain['previous_aborted_parser_frame_restart_events'] = 1
        chain['complete_input_chain'] = (d['a00.frame_done'] == 1 and d['a00.admitted_pixels'] == PIXELS and
            d['b00.clean_commit'] == 1 and d['b00.w0_native_beats'] == PIXELS//8 and
            d['b00.w0_axi_aw'] == d['b00.w0_axi_b'] == PIXELS//128)
    return chain


def committed_frame(before, after, frame_id, bank, sequence, allow_saturated_r0=False, require_r0=True, recovered_restart=False):
    if bank not in range(3) or not 0 <= frame_id <= 0xffffffff:
        raise ValueError('Unexpected frame/bank')
    chain = (live_input_chain(before, after, frame_id, recovered_restart=True) if recovered_restart else
             decoder().compare(before, after, allow_saturated_r0=allow_saturated_r0))
    d, w = chain['counter_delta'], after['words']
    if not chain['complete_counter_chain' if require_r0 else 'complete_input_chain']:
        raise ValueError('Incomplete or faulty real counter chain')
    if (d['a00.frame_start'] != 1 or d['a00.parser_packets'] != 1317 or
            d['a00.parser_pixels'] != PIXELS or d['b00.w0_descriptors'] != 1440 or
            d['b00.abort_ack'] != 0 or w[0xa4c] != frame_id or
            (w[0xb38] >> 8) & 255 != bank or w[0xb38] & 4 or
            w[0xc1c] != sequence or not w[0xc20] & 0x40):
        raise ValueError('Frame identity, geometry, bank or drain mismatch')
    return chain


def stable_display(before, after, sequence, allow_saturated_r0=False, allow_unmeasured=False):
    # Both endpoints already observe the new descriptor. A full frame of takes
    # between them therefore cannot be attributed to the previous descriptor.
    chain = decoder().compare(before, after, allow_saturated_r0=allow_saturated_r0)
    d = chain['counter_delta']
    if (chain['fault_deltas'] or before['words'][0xc1c] != sequence or
            after['words'][0xc1c] != sequence or
            not before['words'][0xc20] & 0x40 or not after['words'][0xc20] & 0x40 or
            d['c00.r0_first_take'] < 1 or
            any(d[k] for k in ['b00.clean_commit', 'b00.w0_native_beats',
                              'b00.w0_axi_aw', 'b00.w0_axi_b'])):
        raise ValueError('No complete R0 interval on stable committed descriptor')
    if d['c00.r0_take'] < PIXELS:
        if not (allow_unmeasured and before['words'][0xc0c] == after['words'][0xc0c] == 0xffffffff):
            raise ValueError('No complete R0 interval on stable committed descriptor')
        chain['display_qualification']='SATURATED_PIXEL_COUNTER_NO_FULL_R0_INTERVAL_CLAIM'
    else:
        if allow_saturated_r0:chain['display_qualification']='FULL_R0_INTERVAL_FROM_EXACT_OR_LOWER_BOUND_PIXELS'
    return chain


def dropped_fcs_frame(before, after, sequence, recovered_restart=False, frame_id=None):
    """Reject corrupt input only after the existing hardware drain ACK."""
    chain = decoder().compare(before, after, allow_saturated_r0=True)
    d, w = chain['counter_delta'], after['words']
    allowed = {'900.staged_bad_packets', '900.recovered_fcs_bad', '900.staged_fcs_bad',
               'a00.frame_bad', 'a00.abort_requests', 'a00.slot_filtered'}
    if set(chain['fault_deltas']) - allowed or not d['900.recovered_fcs_bad']:
        raise ValueError('Unsafe/non-FCS input fault; stop without recovery')
    if (recovered_restart and frame_id is not None and
            set(chain['fault_deltas']) == {'900.recovered_fcs_bad','a00.frame_bad'} and
            d['a00.frame_bad'] == d['a00.frame_start'] == 1 and
            d['a00.abort_requests'] == d['b00.abort_ack'] == 0 and w[0xa4c] == frame_id):
        chain['raw_fault_deltas']=dict(chain['fault_deltas'])
        chain['fault_deltas'].pop('a00.frame_bad')
        chain['previous_aborted_parser_frame_restart_events']=1
    if set(chain['fault_deltas']) == {'900.recovered_fcs_bad'} and d['b00.clean_commit'] == 1:
        # The FCS monitor counts all Ethernet packets; the parser counts CAM0 only.
        complete = (d['a00.frame_done'] == d['a00.frame_start'] == 1 and
            d['a00.admitted_pixels'] == d['a00.parser_pixels'] == PIXELS and
            d['a00.parser_packets'] == 1317 and d['a00.post_fcs_good'] >= 1317 and
            d['b00.w0_descriptors'] == 1440 and d['b00.w0_native_beats'] == PIXELS//8 and
            d['b00.w0_axi_aw'] == d['b00.w0_axi_b'] == PIXELS//128 and
            d['a00.abort_requests'] == d['b00.abort_ack'] == 0 and w[0xc1c] == sequence+1 and
            (w[0xb38] >> 8) & 255 == sequence%3)
        drained = (complete and w[0xa50] & 0xe8 == 8 and w[0xa54] >> 20 == 0 and
            w[0xb30] == 0x10000000 and w[0xb38] & 15 == 0)
        return dict(drained=drained, chain=chain, npu_started=False, committed_rejected=True,
            qualification='SKIPPED_COMMITTED_INPUT_RAW_FCS_DISAGREEMENT_NOT_INFERRED_NOT_CLEARED_AS_GOOD')
    if d['b00.clean_commit'] or d['a00.frame_done'] or w[0xc1c] != sequence:
        raise ValueError('Corrupt input changed committed frame; stop')
    if d['a00.abort_requests'] > 1 or d['b00.abort_ack'] > 1:
        raise ValueError('Unexpected repeated abort; stop')
    drained = (d['a00.abort_requests'] == d['b00.abort_ack'] == 1 and
               d['b00.w0_axi_aw'] == d['b00.w0_axi_b'] and
               w[0xa50] & 0xec == 8 and w[0xa54] >> 20 == 0 and
               w[0xb30] == 0x10000000 and w[0xb38] & 15 == 0 and
               d['a00.post_fcs_good'] + d['900.staged_fcs_bad'] >= 1317)
    return dict(drained=drained, chain=chain, npu_started=False, committed_rejected=False,
                qualification='DROPPED_CORRUPT_INPUT_NOT_INFERRED_NOT_A_CLEAN_FRAME')
