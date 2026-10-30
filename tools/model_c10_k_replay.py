"""Bound the two-tile whole-K replay proposal; this is not an RTL/PPA result."""
import argparse
import json
from pathlib import Path
import re
import time

from run_c10_boot_placement import REPO, read, sha, write


RTL = REPO / 'third_party/p125-npu/rtl/p125_npu_c10_20261028'


def origin(mode, tile):
    if mode == 0:
        return tile * 16, 0
    if mode == 1:
        return (tile // 2) * 16, (tile % 2) * 16
    return 0, tile * 16


def original_packets(mode, m, n):
    packets = []
    for index in range(32):
        packet = []
        for tile in range(4):
            mr, nc = origin(mode, tile)
            for lane in range(8):
                flat = index * 8 + lane
                row, col = mr + flat // 16, nc + flat % 16
                packet.append((row, col) if row < m and col < n else None)
        packets.append(packet)
    return packets


def replay_packets(mode, m, n):
    # Phase0 must retain both tiles for every original output index.
    # Phase1 is joined by index, not emitted as a second 32-packet job.
    first = []
    for index in range(32):
        first.append([])
        for tile in (0, 1):
            mr, nc = origin(mode, tile)
            for lane in range(8):
                flat = index * 8 + lane
                row, col = mr + flat // 16, nc + flat % 16
                first[index].append((row, col) if row < m and col < n else None)
    for index in range(32):
        packet = first[index][:]
        for local_tile in range(2):
            mr, nc = origin(mode, local_tile + 2)
            for lane in range(8):
                flat = index * 8 + lane
                row, col = mr + flat // 16, nc + flat % 16
                packet.append((row, col) if row < m and col < n else None)
        yield packet


def check_sources():
    compute = (RTL / 'P125AdaptiveCompute.sv').read_text()
    if len(re.findall(r'\) pair(?:_\d+)? \(', compute)) != 512:
        raise RuntimeError('original MAC instance contract changed')
    for text in ["wire [7:0]   _enables_31_T = {retire, 3'h0};",
                 "wire [1:0]   ag_2 = (|mode) ? _GEN_4 : 2'h2;",
                 "wire [1:0]   ag_3 = (|mode) ? _GEN_4 : 2'h3;",
                 "wire [1:0]   bg_3 = (|mode) ? {~_bg_T_10, 1'h1} : 2'h0;"]:
        if text not in compute:
            raise RuntimeError('original mode/packet mapping changed: ' + text)
    generic = (RTL / 'p125_graph74_frontend.sv').read_text()
    rgb = (RTL / 'p125_rgb_frontend.sv').read_text()
    for text in ['if(last_nt)begin',
                 'ready_bank[feed_owner][exec_stripe[feed_owner][0]]<=0;',
                 'assign sa_cmdAccumulate[f]=0;assign sa_cmdDefer[f]=0;']:
        if text not in generic:
            raise RuntimeError('generic lifecycle anchor changed')
    for text in ['logic[23:0]mem[0:ADEPTH-1]',
                 'wire release_bank=last_feed&&(nt==OT-1);',
                 "assign sa_cmdAccumulate=1'b0;", "assign sa_cmdDefer=1'b0;"]:
        if text not in rgb:
            raise RuntimeError('RGB lifecycle anchor changed')
    return [RTL / n for n in ['P125AdaptiveCompute.sv', 'p125_rgb_frontend.sv',
                              'p125_graph74_frontend.sv']]


def main(output):
    started = time.monotonic()
    sources = check_sources()
    shapes = beats = coordinates = 0
    for mode, bounds in enumerate([(64, 16), (32, 32), (16, 64)]):
        for m in range(1, bounds[0] + 1):
            for n in range(1, bounds[1] + 1):
                baseline = original_packets(mode, m, n)
                candidate = list(replay_packets(mode, m, n))
                if candidate != baseline:
                    raise RuntimeError('mask/order mismatch')
                valid = [v for packet in candidate for v in packet if v is not None]
                if len(set(valid)) != m * n or len(valid) != m * n:
                    raise RuntimeError('missing/duplicate result coordinate')
                shapes += 1
                beats += len(candidate)
                coordinates += len(valid)
    # K2304 extrema cross the signed24 wrap boundary in both directions.
    # Compare an independent global matrix with ordered phase-local reduction.
    numeric_values = 0
    for mode, (m, n) in enumerate([(64, 16), (32, 32), (16, 64)]):
        for k in [1, 27, 144, 2304]:
            av = [[-128 if k == 2304 else ((r * 37 + x * 19) % 256) - 128
                   for x in range(k)] for r in range(m)]
            bv = [[(127 if c % 2 else -128) if k == 2304 else
                   ((c * 23 + x * 7) % 256) - 128 for x in range(k)] for c in range(n)]
            reference = {(r, c): sum(a * b for a, b in zip(av[r], bv[c]))
                         for r in range(m) for c in range(n)}
            for packet in replay_packets(mode, m, n):
                for coordinate in packet:
                    if coordinate is None:
                        continue
                    r, c = coordinate
                    accumulator = 0
                    for x in range(k):
                        accumulator = (accumulator + av[r][x] * bv[c][x]) & 0xffffffff
                    if accumulator != reference[coordinate] & 0xffffffff:
                        raise RuntimeError('whole-K exact32 mismatch')
                    numeric_values += 1
    physical = REPO / 'evidence/C10_PHYSICAL_ARCHITECTURE_20261029/CONNECTIVITY.json'
    old_model = REPO / 'evidence/C10_FOLDED_MAC_FEEDBACK_20261030/ARCHITECTURE_MODEL.json'
    mapped = read(physical)
    measured = read(old_model)
    sources += [physical, old_model, Path(__file__)]
    result = {
        'status': 'PASS_SOFTWARE_SCHEDULE_MODEL_ONLY_NOT_RTL_OR_PDS',
        'seconds': round(time.monotonic() - started, 3),
        'source_sha256': {str(p): sha(p) for p in sources},
        'checks': {'all_legal_m_n_shapes': shapes, 'output_packets': beats,
                   'valid_coordinates': coordinates, 'numeric_values': numeric_values,
                   'modes': 3, 'k': [1, 27, 144, 2304]},
        'proposal': 'Two physical16x16 tiles replay full K for virtual tiles0/1 then2/3; keep original32x32lane packet order with phase0 indexed retirement storage.',
        'capacity_model_not_mapped': {
            'mac_pairs': [512, 256], 'products_per_feed': [1024, 512],
            'phase0_retirement_geometry': [32, 512],
            'phase0_retirement_bits_exact32': 16384,
            'phase0_1R1W_required': True,
            'apm_z_feedback_contexts': 1,
            'new_k_cache_bits_if_existing_banks_retained': 0,
            'drm_lutram_lut_ff': 'UNKNOWN_UNTIL_MODULE_PDS; no raw-bit DRM claim'},
        'port_and_lifetime_changes': {
            'peak_a_b_read_ports': 'unchanged1R each, doubled total reads',
            'rgb_a_cache': 'existing64x18x24 two-stripe store retains complete K27',
            'generic_a_cache': 'existing ready_bank retained until both K passes and last N',
            'required_rtl_changes': ['Compute controller/tile/retirement',
                                     'RGB read counter and bank release',
                                     'generic read counter and bank release'],
            'phase0_retire_cycles_per_command': 32,
            'phase1_output_cycles_minimum_per_command': 32,
            'output_backpressure': 'must stall next command and preserve both phases; not yet RTL verified',
            'extra_ddr_payload_bytes_if_lifecycle_proven': 0,
            'ddr_axi_transaction_count': 'UNKNOWN; changed producer cadence may repack bursts'},
        'performance_projection_not_bound': {
            'old_measured_virtual_feeds': measured['virtual_feed_beats'],
            'old_measured_hardware_cycles': measured['same_clock_projection']['baseline_cycles_at_functional_UI170_NPU100'],
            'add_feed_cycles': measured['virtual_feed_beats'],
            'unmodeled': 'extra retire/drain cycles, loss of overlap, actual CPU125/NPU50, other DDR clients and backpressure; no FPS guarantee'},
        'physical_basis': {'operand_to_apm_geometry': mapped['operand_register_to_apm_edges'],
                           'cause_limit': 'Measured placement distance, not uniquely identified Router blocking nets'},
        'decision': 'SOFTWARE_MODEL_FEASIBLE_ONLY; candidate requires real RTL replay/ownership tests and PDS. Do not retry feedback folding or infer physical benefit from APM/FF projection.',
        'stop': 'Reject if retaining original A/B ports/lifetimes fails, retired packets need external DDR, or module mapping adds substantial DRM/FF/MUX. Full74/SoC/Place remain mandatory.'}
    if output:
        output.parent.mkdir(parents=True, exist_ok=True)
        if output.exists():
            raise RuntimeError('immutable model result already exists')
        write(output, result)
    print(json.dumps({k: result[k] for k in ['status', 'seconds', 'checks', 'decision']}))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path)
    main(parser.parse_args().out)
