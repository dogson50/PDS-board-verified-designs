"""Read-only fixed-graph/port/traffic budget. Never an RTL or PDS qualification."""
import argparse
from collections import Counter
from datetime import datetime
import math
from pathlib import Path
import re
import subprocess

from run_c10_boot_placement import REPO, read, sha, write


EXP = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments')
DATA = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload')
OUT = REPO / 'evidence/C10_VISION_SOC_LITE_REVIEW_20261030'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--verify', action='store_true',
                        help='recompute and compare the existing budget without writing files')
    args = parser.parse_args()
    graph_path = DATA / 'connected_graph.json'
    oracle_path = DATA / 'RAW_ORACLE.json'
    header = REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/software/graph74.h'
    graph, oracle = read(graph_path), read(oracle_path)
    rows = [[int(v, 16) for v in re.findall(r'0x([0-9a-f]+)u', row)]
            for row in re.findall(r'\{([^{}\n]+)\}', header.read_text())]
    rows = [row for row in rows if len(row) == 22]
    if len(rows) != 74 or len(graph['ops']) != 74:
        raise RuntimeError('graph count mismatch')
    frozen = read(REPO / 'evidence/C10_FOLDED_MAC_FEEDBACK_20261030/SOC_RAM_MAPPING.json')['baseline']
    baseline_result = REPO / 'evidence/C10_BOOT_READ_PORTS_20261029/full74/RESULT.json'
    old_log = '\n'.join(read(baseline_result)['markers'])
    observed = {int(op): {'reported_cumulative_cycle': int(cycle), 'accepted_feed_ticks': int(feed),
                         'accepted_load_ticks': int(load)} for op, cycle, feed, load in re.findall(
        r'CPU74_OP_PASS op=(\d+) cycles=(\d+).*?feed_ticks=(\d+) load_ticks=(\d+)', old_log)}
    oracle_products = {o['id']: o['products'] for o in oracle['ops']}
    layers = []
    for o, desc in zip(graph['ops'], rows):
        keys = ['kind', 'h', 'w', 'src_h', 'src_w', 'cin', 'cout', 'k', 'stride', 'activation']
        if [o[k] for k in keys] != desc[:10] or o['dst'] != desc[13]:
            raise RuntimeError('firmware descriptor mismatch op=' + str(o['id']))
        conv = o['kind'] == 1
        k = o['cin'] * o['k'] ** 2 if conv else 0
        macs = o['h'] * o['w'] * o['cout'] * k
        if conv and macs != oracle_products[o['id']]:
            raise RuntimeError('independent oracle product mismatch')
        groups = sum(s['groups'] for s in o['source_views']['segments'])
        nt = math.ceil(o['cout'] / 16) if conv else 0
        spatial = math.ceil(o['h'] / 4) * math.ceil(o['w'] / 4) if conv else 0
        extent = 3 * o['stride'] + o['k'] if conv else 0
        # Preserve the actual group16 DDR layout, including first-layer padding.
        # An aligned row may start at byte16 of a 32B beat; include that offset.
        row_bytes = math.ceil((extent * 16 + 16) / 32) * 32 if conv else 0
        patch_bytes = spatial * nt * extent ** 2 * groups * 16
        aligned_patch_bytes = spatial * nt * extent * groups * row_bytes
        weight = math.ceil(o['cin'] / 16) * 16 * nt * 16 * o['k'] ** 2 if conv else 0
        if o['kind'] == 2:
            other_read = o['bytes'] * 2
        elif o['kind'] == 3:
            other_read = o['src_h'] * o['src_w'] * groups * 16
        elif o['kind'] == 4:
            other_read = o['bytes'] // 4
        else:
            other_read = 0
        layers.append({
            'id': o['id'], 'name': o['name'], 'kind': o['kind'],
            'input_hwc': [o['src_h'], o['src_w'], o['cin']],
            'output_hwc': [o['h'], o['w'], o['cout']], 'output_ddr_bytes': o['bytes'],
            'input_views': o['source_views'], 'output_dma_offset': o['dst'],
            'weight_dma_offset': o['weight'], 'bias_dma_offset': o['bias'],
            'k': k, 'macs': macs, 'physical_output_tiles': spatial * nt,
            'raw_weight_bytes': o['cin'] * o['cout'] * o['k'] ** 2 if conv else 0,
            'group16_weight_ddr_bytes': weight,
            'weight_reuse_positions': o['h'] * o['w'] if conv else 0,
            'input_tile_rereads_per_output_group': nt,
            'patch_read_bytes_unaligned_upper': patch_bytes,
            'patch_read_bytes_32B_aligned_upper': aligned_patch_bytes,
            'nonconv_read_bytes_single_scan': other_read,
            'patch_row_dma_commands_upper': spatial * nt * extent * groups,
            'tile256_products_ideal_compute_cycles': spatial * nt * k,
            'tile256_compute_retire_cycles': spatial * nt * (k + 36) if conv else 0,
            'baseline_observed': observed.get(o['id']),
        })
    totals = {k: sum(o[k] for o in layers) for k in [
        'macs', 'raw_weight_bytes', 'group16_weight_ddr_bytes', 'output_ddr_bytes',
        'patch_read_bytes_unaligned_upper', 'patch_read_bytes_32B_aligned_upper',
        'nonconv_read_bytes_single_scan', 'patch_row_dma_commands_upper',
        'tile256_products_ideal_compute_cycles', 'tile256_compute_retire_cycles']}
    if totals['macs'] != 4371456000 or totals['output_ddr_bytes'] != 17555200:
        raise RuntimeError('fixed workload changed')
    post_read = sum(h['box_bytes'] + h['class_bytes'] for h in graph['heads'])
    camera_and_input = 1280 * 720 * 3 + graph['input_contract']['input_bytes']
    bias_bytes = sum(o['cout'] * 4 for o in graph['ops'] if o['kind'] == 1)
    traffic = (totals['patch_read_bytes_32B_aligned_upper'] + totals['group16_weight_ddr_bytes']
               + totals['output_ddr_bytes'] + totals['nonconv_read_bytes_single_scan']
               + post_read + camera_and_input + bias_bytes)
    npu_groups = {k: v for k, v in frozen['groups'].items()
                  if k.startswith(('p125_', 'post_record'))}
    npu_drm = sum(npu_groups.values())
    external = frozen['drm_equivalent'] - npu_drm
    image = REPO / 'docs/contest/2026-pango-fpga-innovation-track-topic-guide.pdf'
    paths = [graph_path, oracle_path, header, baseline_result, image,
             REPO / 'evidence/C10_FOLDED_MAC_FEEDBACK_20261030/SOC_RAM_MAPPING.json',
             REPO / 'evidence/C10_PHYSICAL_ARCHITECTURE_20261029/CONNECTIVITY.json',
             REPO / 'evidence/C10_K_REPLAY_SCREEN_20261030/r2/DECISION.json',
             REPO / 'evidence/C10_FULL_MODEL_CPU_SD_20261030/RESULT.json']
    physical = read(paths[6])
    result = {
        'status': 'ARCHITECTURE_BUDGET_ONLY_NOT_RTL_PDS_OR_BANDWIDTH_PROOF',
        'created_at': datetime.now().astimezone().isoformat(),
        'source_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO, text=True).strip(),
        'contest': {'pdf': str(image), 'pdf_pages': [10, 11],
            'must_keep': ['RV32I', '>=3 pipeline stages with hazard/branch handling',
                          'UART/GPIO', 'CoreMark1.0 >=10seconds', 'real FPGA application'],
            'advanced_kept': ['existing I/D/L2 Cache', 'branch prediction', 'traps/interrupts', 'AI']},
        'model_identity': {'model': graph['model'], 'ultralytics': graph['ultralytics'],
            'checkpoint_sha256_reported_not_checkpoint_file_verified': graph['model_sha256'],
            'input': graph['input_contract']['source'], 'class_channels': 80,
            'face_weights_qualification': 'NOT_PROVEN_80CLASS_BUS_REFERENCE_IS_NOT_FACE_DETECTOR',
            'quantization': graph['quantization']},
        'counts': dict(Counter(str(o['kind']) for o in graph['ops'])),
        'totals': totals, 'estimated_frame_ddr_bytes': traffic,
        'preprocess_ddr_bytes': camera_and_input, 'post_ddr_read_bytes': post_read,
        'bias_bytes': bias_bytes,
        'traffic_limits': 'Upper payload budget for explicit row-gather and group16 padding, not DDR controller simulation. Padding clips may reduce it; row-major vs group-major conversion,4KiB splits, read turnaround, refresh, arbitration and faults must be tested. No tensor/references preloaded into the DUT.',
        'tile': {'m': 16, 'n': 16, 'spatial': [4, 4], 'products_per_feed': 256,
            'mac_pair_apm_lower_bound': 128, 'npu_hz': 50000000,
            'local_a_read_bits_per_cycle': 128, 'local_b_read_bits_per_cycle': 128,
            'contexts': 1, 'cross_tile_operand_edges': 0,
            'max_k': max(o['k'] for o in layers),
            'a_page_bytes': 16 * 2304, 'b_page_bytes': 16 * 2304,
            'ports': 'Two independent A pages ping-pong; one B page retained for all spatial tiles of an N16 output group. Each bank1R1W, common K read index; output data immutable through W/B/Fence.',
            'ram_budget': '3x128bit fullK pages: capacity lower bound24DRM, conservative aspect/port allowance48..60DRM. Pool line5x20x128=12800B plus output/FIFO/post/table budget; total NPU<=96DRM is a design cap, not a mapped result.'},
        'performance': {'ideal_core_seconds_at_50mhz': totals['tile256_products_ideal_compute_cycles'] / 5e7,
            'core_with_retire_seconds_at_50mhz': totals['tile256_compute_retire_cycles'] / 5e7,
            'planning_frame_seconds': [0.65, 1.0], 'planning_fps': [1.0, 1.5385],
            'required_npu_payload_bandwidth_at_fast_plan_Bps': traffic / 0.65,
            'video_upper_reserved_Bps': 1280 * 720 * 4 * 60 * 2,
            'cpu_reserved_Bps_assumption': 100000000,
            'ddr_validation_gate_Bps': 1000000000,
            'critical_command_rate': totals['patch_row_dma_commands_upper'] / 0.65,
            'warning': 'No measured new throughput. Small64..160B row bursts and command rate may invalidate this plan despite a 256bit125MHz internal4GB/s peak.'},
        'ppa': {'measured_baseline_soc_drm': frozen['drm_equivalent'],
            'actual_baseline_npu_drm_groups': npu_groups, 'actual_npu_drm': npu_drm,
            'non_npu_drm_kept_budget_anchor': external,
            'soc_drm_budget_range_not_measured': [external + 64, external + 96],
            'soc_caps_not_predictions': {'lut': 90000, 'ff': 75000, 'drm': 270, 'apm': 220, 'lutram': 11000},
            'freertos_removal_guaranteed_drm_saving': 0},
        'physical_evidence': {k: physical[k] for k in ['scope', 'actual_macro_counts',
            'pair_instances', 'pairs_missing_apm_site', 'operand_register_to_apm_edges', 'limitations']},
        'generator': {'frozen_compute': 'CIRCT firtool1.62.1 generated1,390,694B RTL',
            'published_scala_fir_mlir_source': 'NOT_PRESENT_IN_TRACKED_WORKTREE',
            'policy': 'Version a small Tile/scheduler source and generated address table. No million-byte textual PE surgery or modification to upstream.'},
        'decision': 'KEEP_ARCHITECTURAL_DIRECTION_REJECT_IMMEDIATE_PRODUCTION_SWITCH',
        'prototype': 'NOT_STARTED: final face checkpoint/quantization contract, bounded row-gather throughput and exact local RAM aspect/port mapping are not yet proven. No new branch, RTL or EDA.',
        'next_single_task': 'Freeze and independently validate the final trained model/quantization/head-class contract before fixing a dedicated schedule; retain current Graph74 as a regression workload.',
        'layers': layers,
        'sha256': {str(p): sha(p) for p in paths},
    }
    if args.verify:
        saved = read(OUT / 'MODEL.json')
        for key in result:
            if key not in ('created_at', 'source_commit') and saved[key] != result[key]:
                raise RuntimeError('saved architecture budget differs: ' + key)
        saved_contest = read(OUT / 'CONTEST.json')
        if saved_contest['source_sha256'] != sha(image):
            raise RuntimeError('contest source changed')
        print({'status': 'PASS_READ_ONLY_BUDGET_RECOMPUTATION_AND_INPUT_SHA',
               'ops': len(layers), 'macs': totals['macs'],
               'model_json_sha256': sha(OUT / 'MODEL.json')})
        return
    OUT.mkdir(exist_ok=False)
    write(OUT / 'MODEL.json', result)
    from pypdf import PdfReader
    pdf = PdfReader(str(image))
    write(OUT / 'CONTEST.json', {'source_sha256': sha(image),
        'pages': {str(i + 1): pdf.pages[i].extract_text() for i in [9, 10]}})
    import fitz
    folder = EXP / 'vision_soc_lite_review_20261030'
    folder.mkdir(exist_ok=False)
    source = fitz.open(image)
    for i in [9, 10]:
        source[i].get_pixmap(matrix=fitz.Matrix(1.2, 1.2)).save(folder / ('contest_page' + str(i+1) + '.png'))
    print({k: result[k] for k in ['status', 'totals', 'estimated_frame_ddr_bytes', 'ppa', 'decision']})


if __name__ == '__main__':
    main()
