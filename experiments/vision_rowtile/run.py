"""One isolated TILE4 row-reuse prototype; no production RTL or physical flow."""
import argparse
from collections import Counter
from datetime import datetime
import json
import math
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import zlib

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools'))
from run_c10_boot_placement import read, sha, write, PDS
from run_c10_k_replay import step, mapped_counts, MODELSIM, VENDOR, RTL
from run_c10_sd_cpu import wsl
from modelsim_result_gate import result_gate

HERE = Path(__file__).resolve().parent
OUT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_rowtile_r1')
EVIDENCE = REPO / 'evidence/C10_VISION_ROWTILE_20261030'
DATA = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload')
SOURCE = HERE / 'vision_rowtile.sv'
FIXTURE_DIR = OUT / 'fixtures'
FIXTURE_RECORD = OUT / 'FIXTURES.json'
SOURCES = [SOURCE, RTL / 'bbl_mac2_s8_exact.sv', RTL / 'bbl_mac2_s8_apm.sv',
           RTL / 'p125_post_stream.sv']


def tileoff(y, x, c, h, w):
    assert h % 4 == 0 and w % 4 == 0
    return (((c // 16 * (h // 4) + y // 4) * (w // 4) + x // 4) * 16 +
            y % 4 * 4 + x % 4) * 16 + c % 16


def signed(byte):
    return byte if byte < 128 else byte - 256


def bursts(address, byte_count):
    while byte_count:
        count = min(4096 - address % 4096, byte_count)
        yield count
        address += count
        byte_count -= count


def model():
    graph = read(DATA / 'connected_graph.json')
    old = read(REPO / 'evidence/C10_VISION_SOC_LITE_REVIEW_20261030/MODEL.json')
    rows = []
    for resolution in [640, 416, 320]:
        scale = resolution / 640
        for name, tiles in [('A_single', 1), ('B_two_N_groups', 2), ('C_four_N_groups', 4)]:
            layers = []
            hist = Counter()
            for o in graph['ops']:
                if o['kind'] != 1:
                    continue
                h, w, sh, sw = [round(o[k] * scale) for k in ['h', 'w', 'src_h', 'src_w']]
                ph, pw = math.ceil(sh / 4) * 4, math.ceil(sw / 4) * 4
                groups = math.ceil(o['cin'] / 16)
                batches = math.ceil(o['cout'] / (16 * tiles))
                tensor_read = ph * pw * groups * 16 * batches
                oc_groups = math.ceil(o['cout'] / 16)
                weight = (432 if o['id'] == 0 else groups * oc_groups * o['k'] ** 2 * 256)
                output = math.ceil(h / 4) * 4 * math.ceil(w / 4) * 4 * oc_groups * 16
                # The unmodified640 layout is exact. Scaled layouts require new
                # generated addresses/Golden; align hypothetical group0 to4KiB.
                for _ in range(batches):
                    for g in range(groups):
                        for strip in range(ph // 4):
                            address = g * ph * pw * 16 + strip * pw * 64
                            hist.update(bursts(address, pw * 64))
                k = o['cin'] * o['k'] ** 2
                block_count = h * math.ceil(w / 16) * batches
                execute = block_count * (k + 22)
                macs = h * w * o['cout'] * k
                layers.append({'op': o['id'], 'shape': [h, w, o['cin'], o['cout']],
                    'k': k, 'macs': macs, 'input_ddr_bytes': tensor_read,
                    'weight_ddr_bytes': weight, 'output_ddr_bytes': output,
                    'compute_and_retire_cycles': execute,
                    'row_cache_capacity_bytes': 8 * pw * groups * 16})
            totals = {k: sum(v[k] for v in layers) for k in ['macs', 'input_ddr_bytes',
                'weight_ddr_bytes', 'output_ddr_bytes', 'compute_and_retire_cycles']}
            nonconv = sum(o['bytes'] * (3 if o['kind'] == 2 else 2)
                          for o in graph['ops'] if o['kind'] != 1) * scale ** 2
            preprocess = round(old['preprocess_ddr_bytes'] * scale ** 2)
            post = round(old['post_ddr_read_bytes'] * scale ** 2)
            bias = old['bias_bytes']
            payload = sum(totals[k] for k in ['input_ddr_bytes', 'weight_ddr_bytes', 'output_ddr_bytes']) + nonconv + preprocess + post + bias
            compute_seconds = totals['compute_and_retire_cycles'] / 5e7
            # Serial load/execute/store, no assumed ideal overlap. The full
            # graph adapter and physical shared-DDR throughput do not yet exist.
            planning = [compute_seconds + payload / bw + sum(hist.values()) * 0.5e-6
                        for bw in [600e6, 300e6]]
            rows.append({'resolution': resolution, 'dataflow': name, 'tiles': tiles,
                'products_per_cycle': tiles * 256, 'compute_apm_lower_bound': tiles * 128,
                'totals': totals, 'predicted_payload_bytes': round(payload),
                'other_payload_bytes': {'nonconv_rough': round(nonconv),
                    'preprocess': preprocess, 'post': post, 'bias': bias},
                'input_burst_histogram_bytes': dict(sorted(hist.items())),
                'input_commands': sum(hist.values()),
                'input_average_burst_bytes': totals['input_ddr_bytes'] / sum(hist.values()),
                'arithmetic_min_seconds': totals['macs'] / (tiles * 256 * 5e7),
                'planned_serial_seconds_not_measured': planning,
                'planned_fps_not_measured': [1 / planning[1], 1 / planning[0]],
                'compute_utilization_including_shape_retire_only': totals['macs'] /
                    (totals['compute_and_retire_cycles'] * tiles * 256),
                'layers': layers})
    baseline = read(REPO / 'evidence/C10_BOOT_READ_PORTS_20261029/full74/RESULT.json')
    markers = [line for line in baseline['markers'] if line.startswith('PASS P125_CPU74')]
    result = {'status': 'ANALYTICAL_COMPARISON_NOT_RTL_OR_SUSTAINABLE_DDR_PROOF',
        'created_at': datetime.now().astimezone().isoformat(),
        'reference_model': 'Frozen80class YOLOv8n bus reference, NOT final face model',
        'old_patch_budget': {k: old[k] for k in ['estimated_frame_ddr_bytes', 'totals']},
        'actual_baseline_full74_marker': markers,
        'baseline_traffic_bytes': 'UNKNOWN: AW/AR command counts are not payload bytes',
        'theoretical_communication_lower_bound': 'Each consumed tensor view read once, each output written once, each weight read once; no cache, padding, bank conflict or arbitration overhead. Not an attainable general lower bound for this SRAM size.',
        'scaled_model_status': '320/416 MAC and address-layout estimates only; same weights are usable for a fully-convolutional reference but new input/calibration/Golden/post grids and accuracy validation are required. Current prototype keeps exact640 TILE4 addresses and cannot claim scaled graph qualification.',
        'model_recommendation': '320 YOLOv8n person demonstration with the existing80class weights as reference; no unproven face weights. Final training checkpoint remains replaceable, not baked into Tile RTL.',
        'prototype_choice': 'A_single M16N16, fullK B residency and8-row16-bank input cache, four-row output burst packing',
        'scope': 'Model A/B/C are alternatives, not three RTL candidates. Only A is prototyped. No automatic Full74/SoC/Place/Route.',
        'rows': rows,
        'sha256': {str(p): sha(p) for p in [DATA / 'connected_graph.json',
            REPO / 'evidence/C10_VISION_SOC_LITE_REVIEW_20261030/MODEL.json',
            REPO / 'evidence/C10_PHYSICAL_ARCHITECTURE_20261029/CONNECTIVITY.json']}}
    EVIDENCE.mkdir(exist_ok=True)
    result['supersedes'] = 'MODEL.json: omitted preprocess/post/bias in new budget; op0 compact weights corrected. Original retained.'
    result['limitations'] = ['Nonconv traffic is a rough graph-byte budget, not an exact trace.',
        'All burst histograms count input fetch only; DDR throughput and command setup cost are assumptions.',
        'No measured original C10 payload-byte count; compare old patch design budget, not actual C10 traffic.',
        'Model assumes full output height per command, reusing the ring across4-row writebacks; directed tests cover4 rows only.',
        'B/C require multicast/local output-group architecture not implemented in the single-Tile RTL.']
    if (EVIDENCE / 'MODEL_CORRECTED.json').exists():
        raise RuntimeError('immutable corrected analytical result already exists')
    write(EVIDENCE / 'MODEL_CORRECTED.json', result)
    for row in rows:
        print({k: row[k] for k in ['resolution', 'dataflow', 'predicted_payload_bytes',
              'input_commands', 'input_average_burst_bytes', 'planned_fps_not_measured']})


def prepare():
    OUT.mkdir(exist_ok=True)
    fixtures = FIXTURE_DIR
    if FIXTURE_RECORD.exists():
        raise RuntimeError('immutable fixtures already complete')
    fixtures.mkdir(exist_ok=True)
    graph = read(DATA / 'connected_graph.json')
    oracle = read(DATA / 'RAW_ORACLE.json')
    raw = (DATA / 'full_raw_int32.bin').read_bytes()
    quant = (DATA / 'full_quant_reference.bin').read_bytes()
    reference = (DATA / 'connected_reference.bin').read_bytes()
    if sha(DATA / 'full_raw_int32.bin') != oracle['raw_sha256']:
        raise RuntimeError('independent raw oracle changed')
    if sha(DATA / 'full_quant_reference.bin') != oracle['quant_sha256']:
        raise RuntimeError('independent quant oracle changed')
    tensor = {o['name']: o for o in graph['ops']}
    sparse = {int(a, 16): int(v, 16) for a, v in
              (line.split() for line in (DATA / 'connected_model.hex').read_text().splitlines() if line.strip())}
    lut = [int(v, 16) for v in (RTL / 'silu.mem').read_text().split()]
    all_cases = []
    reports = []
    # Real input/output shapes, original addresses, source-group offset and
    # high/low spatial edges. Reference activations are module boundary inputs.
    jobs = [(0, 0, 0), (2, 0, 1), (7, 0, 0), (9, 0, 1), (68, 16, 2)]
    for fixture, (op_id, y0, ocg) in enumerate(jobs + [(None, 0, 0), (None, 0, 0)]):
        synthetic = op_id is None
        if not synthetic:
            o = graph['ops'][op_id]
            view = o['source_views']['segments']
            if len(view) != 1:
                raise RuntimeError('prototype currently qualifies one source segment only')
            seg = view[0]
            src_off = 0 if seg['tensor'] == 'input' else tensor[seg['tensor']]['gold_offset']
            sh, sw, cin, oh, ow, kernel = [o[k] for k in ['src_h', 'src_w', 'cin', 'h', 'w', 'k']]
            stride = o['stride']; n = min(16, o['cout'] - ocg * 16)
            source = o['src'][0]; weight = o['weight'] + ocg * 0x20000
            bias = o['bias'] + ocg * 64; dst = o['dst'] + ocg * oh * ow * 16
            offset = seg['offset']; shift = o['shift']; activation = o['activation']
        else:
            sh = sw = oh = ow = 20 if fixture == 6 else 8
            cin = 256 if fixture == 6 else 1
            kernel = 3 if fixture == 6 else 1; stride = 1
            n = 16 if fixture == 6 else 1; source = 0x100000; weight = 0x4000000
            bias = 0x6d00000; dst = 0x1800000; offset = 0; shift = 9 if fixture == 6 else 3; activation = 0
        mem = {}
        groups = math.ceil(cin / 16)
        for group in range(groups):
            for yy in range(sh):
                for xx in range(sw):
                    address = source + tileoff(yy, xx, (group + offset) * 16, sh, sw)
                    if synthetic:
                        data = bytes([128] * 16) if fixture == 6 else bytes([((xx + yy * 3) % 7) - 3 & 255] + [0] * 15)
                    else:
                        off = src_off + tileoff(yy, xx, (group + offset) * 16, sh, sw)
                        data = reference[off:off + 16]
                    mem[address] = int.from_bytes(data, 'little')
        compact = not synthetic and op_id == 0
        for group in range(groups):
            for pos in range(kernel * kernel * (cin if compact else 16)):
                address = weight + group * 4096 + pos * 16
                mem[address] = int.from_bytes(bytes([128 if c % 2 == 0 else 127 for c in range(16)]), 'little') if fixture == 6 else (
                    int.from_bytes(bytes([2] + [0] * 15), 'little') if synthetic else sparse.get(address, 0))
        for word in range(4):
            mem[bias + word * 16] = 0 if synthetic else sparse.get(bias + word * 16, 0)
        rows = 12 if op_id == 9 and FIXTURE_DIR.name != 'fixtures' else 4
        expected = {}
        checks = 0
        for yy in range(y0, y0 + rows):
            for xx in range(ow):
                rv = []; qv = []; av = []
                for c in range(16):
                    total = 0
                    if c < n:
                        for ky in range(kernel):
                            iy = yy * stride + ky - kernel // 2
                            if not 0 <= iy < sh:
                                continue
                            for kx in range(kernel):
                                ix = xx * stride + kx - kernel // 2
                                if not 0 <= ix < sw:
                                    continue
                                for ic in range(cin):
                                    aa = source + tileoff(iy, ix, (ic // 16 + offset) * 16, sh, sw)
                                    aa = signed(mem[aa] >> (8 * (ic % 16)) & 255)
                                    wa = weight + (((ky * kernel + kx) * cin + ic) * 16 if compact else
                                        (ic // 16) * 4096 + ((ky * kernel + kx) * 16 + ic % 16) * 16)
                                    bb = mem[wa]
                                    total += aa * signed(bb >> (8 * c) & 255)
                    b = mem[bias + c // 4 * 16] >> (32 * (c % 4)) & 0xffffffff
                    if b >= 2 ** 31:
                        b -= 2 ** 32
                    q = max(-128, min(127, (total + b) >> shift)) & 255
                    act = lut[q] if activation else q
                    if not synthetic:
                        off = tileoff(yy, xx, ocg * 16 + c, oh, ow)
                        golden_raw = struct.unpack_from('<i', raw, (oracle['ops'][op_id]['raw_offset'] + off) * 4)[0]
                        golden_quant = quant[oracle['ops'][op_id]['quant_offset'] + off]
                        golden_act = reference[o['gold_offset'] + off]
                        if (total, q, act) != (golden_raw, golden_quant, golden_act):
                            raise RuntimeError('independent fixture mismatch op%d y%d x%d c%d: %r != %r' %
                                (op_id, yy, xx, c, (total, q, act), (golden_raw, golden_quant, golden_act)))
                        checks += 1
                    rv.append(total & 0xffffffff); qv.append(q); av.append(act if c < n else 0)
                expected[yy * ow + xx] = (sum(v << (32 * i) for i, v in enumerate(rv)),
                    int.from_bytes(bytes(qv), 'little'), int.from_bytes(bytes(av), 'little'))
        data_file = fixtures / ('data_%d.hex' % fixture)
        expected_file = fixtures / ('expect_%d.hex' % fixture)
        data_file.write_text(''.join('%08x %032x\n' % p for p in sorted(mem.items())))
        expected_file.write_text(''.join('%08x %0128x %032x %032x\n' % ((pixel,) + values)
                                       for pixel, values in expected.items()))
        cfg = [fixture, fixture, sh, sw, oh, ow, cin, n, int(kernel == 3), int(stride == 2),
               activation, shift, offset, y0, rows, source, weight, bias, dst, 0, 0, int(compact)]
        all_cases.append(cfg)
        reports.append({'fixture': fixture, 'op': op_id, 'synthetic': synthetic,
            'shape': [sh, sw, cin, oh, ow, n], 'y': y0, 'rows': rows, 'oc_group': ocg,
            'k': kernel * kernel * cin, 'independent_raw_quant_act_checks': checks,
            'oracle_pixels': len(expected), 'data_sha256': sha(data_file),
            'expected_sha256': sha(expected_file), 'weight_source_missing_records': 'zero bytes follow the frozen dense-loader zero-initialization contract, not reference outputs'})
    # Same actual fixture: read error, BRESP error, illegal descriptor, and reset
    # in the firstMAC stream followed by a complete fresh command.
    for case_id, fault, reset_after in [(100, 1, 0), (101, 2, 0), (102, 3, 0), (103, 0, 10)]:
        cfg = all_cases[1][:]
        cfg[0] = case_id;cfg[19] = fault;cfg[20] = reset_after
        if fault == 3:
            cfg[15] += 1
        all_cases.append(cfg)
    (fixtures / 'cases.hex').write_text('\n'.join(' '.join('%x' % v for v in row) for row in all_cases) + '\n')
    shutil.copy2(RTL / 'silu.mem', fixtures / 'silu.mem')
    inputs = [DATA / n for n in ['connected_graph.json', 'connected_model.hex',
              'RAW_ORACLE.json', 'connected_reference.bin', 'full_raw_int32.bin', 'full_quant_reference.bin']]
    record = {'status': 'PASS_INDEPENDENT_FIXTURE_RAW_QUANT_ACT_ORACLE_NOT_RTL',
        'source_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO, text=True).strip(),
        'fixtures': reports, 'cases': all_cases, 'source_sha256': {str(p): sha(p) for p in inputs},
        'fixture_sha256': {str(p): sha(p) for p in fixtures.iterdir()},
        'scope': 'Real640 Graph layer inputs are frozen upstream activation references at MODULE boundaries. They are not loaded as predicted DUT outputs or evidence of newFull74/CPU/SD execution.',
        'initial_disk_free_bytes': {drive: shutil.disk_usage(drive + ':/').free for drive in ['A', 'C', 'D']}}
    write(FIXTURE_RECORD, record)
    EVIDENCE.mkdir(exist_ok=True)
    write(EVIDENCE / FIXTURE_RECORD.name, record)
    print({'status': record['status'], 'cases': len(all_cases), 'numeric_checks': sum(x['independent_raw_quant_act_checks'] for x in reports)})


def identity():
    record = read(FIXTURE_RECORD)
    for path, expected in record['fixture_sha256'].items():
        if sha(Path(path)) != expected:
            raise RuntimeError('fixture changed: ' + path)
    return {str(p): sha(p) for p in SOURCES + [RTL / 'silu.mem']}


def simulate(engine, attempt):
    locked = identity()
    out = OUT / ('%s_r%d' % (engine, attempt))
    out.mkdir(exist_ok=False)
    shutil.copy2(RTL / 'silu.mem', out / 'silu.mem')
    if engine == 'modelsim':
        ini = out / 'modelsim.ini'
        ini.write_text('[Library]\nwork = ' + (out / 'work').as_posix() + '\n')
        rows = [step(out, 'library', [MODELSIM / 'vlib.exe', 'work'], 30),
            step(out, 'compile', [MODELSIM / 'vlog.exe', '-sv', '-modelsimini', ini,
                *SOURCES, VENDOR / 'GTP_APM_E2.v', VENDOR / 'GTP_GRS.v', HERE / 'tb_vision_rowtile.sv'], 90),
            step(out, 'simulate', [MODELSIM / 'vsim.exe', '-batch', '-modelsimini', ini,
                '-onfinish', 'stop', 'work.tb_vision_rowtile', '+DATA=' + FIXTURE_DIR.as_posix(),
                '-do', result_gate('ROWTILE_DIRECTED_PASS', out / 'qualification.done')], 180)]
    else:
        obj = '/tmp/c10-vision-rowtile-20261030-r%d-obj' % attempt
        rows = [step(out, 'compile', ['wsl', '-d', 'Ubuntu-A', '--', 'verilator',
            '--cc', '--exe', '--build', '--assert', '-Wno-fatal', '-j', '2',
            '--top-module', 'vision_rowtile', '-Mdir', obj, '-o', 'sim',
            '-CFLAGS', '-std=c++17 -O1', *[wsl(p) for p in SOURCES],
            wsl(HERE / 'compare.cpp')], 300),
            step(out, 'simulate', ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(out), '--',
                'timeout', '120s', 'stdbuf', '-oL', '-eL', obj + '/sim', wsl(FIXTURE_DIR)], 130)]
    log = (out / 'simulate.log').read_text(errors='replace')
    if 'ROWTILE_DIRECTED_PASS' not in log:
        raise RuntimeError('missing final module qualification marker')
    if identity() != locked:
        raise RuntimeError('RTL or ROM changed during verification')
    result = {'status': 'PASS_' + engine.upper() + '_MODULE_REFERENCE_LAYER_REPLAY_ONLY',
        'fixture_manifest': str(FIXTURE_RECORD),
        'steps': rows, 'input_sha256': locked, 'test_driver_sha256': sha(HERE / ('compare.cpp' if engine == 'verilator' else 'tb_vision_rowtile.sv')),
        'markers': [line.strip() for line in log.splitlines() if 'ROWTILE_' in line],
        'scope': 'No CPU/SD/Full74/CDC/SoC or board qualification', 'directory': str(out)}
    for p in [OUT / (engine.upper() + '.json'), EVIDENCE / (engine.upper() + '.json'), EVIDENCE / (engine + '_simulate.log')]:
        if p.exists():
            archive = p.with_name(p.stem + '_prior_r1' + p.suffix)
            if archive.exists():
                raise RuntimeError('prior result already archived')
            shutil.copy2(p, archive)
    write(OUT / (engine.upper() + '.json'), result)
    write(EVIDENCE / (engine.upper() + '.json'), result)
    shutil.copy2(out / 'simulate.log', EVIDENCE / (engine + '_simulate.log'))
    print({'status': result['status'], 'seconds': rows[-1]['seconds']})


def synth():
    locked = identity()
    for name in ['MODELSIM', 'VERILATOR']:
        r = read(OUT / (name + '.json'))
        if r['input_sha256'] != locked or not r['status'].startswith('PASS_'):
            raise RuntimeError('same-source two-tool qualification incomplete')
    out = OUT / 'module_synth'
    out.mkdir(exist_ok=False)
    fdc = out / 'npu50.fdc'
    fdc.write_text('create_clock -name npu_clk_50 -period 20 [get_ports clock]\n')
    tcl = out / 'run.tcl'
    rom_source = (out / 'silu.mem').as_posix()
    shutil.copy2(RTL / 'silu.mem', out / 'silu.mem')
    # Use an explicit existing ROM path; PDS synthesis changes working directories.
    candidate = out / SOURCE.name
    candidate.write_text(SOURCE.read_text().replace('parameter LUT_FILE="silu.mem"',
                         'parameter LUT_FILE="' + rom_source + '"'))
    inputs = [candidate] + SOURCES[1:]
    tcl.write_text('''create_project {%s} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
%s
add_constraint {%s}
set_option -options {top_module vision_rowtile top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
if {[catch {wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 9} message]} {
 puts "ROWTILE_MODULE_BUDGET_STOP $message"
 catch {stop_flow -all}
 save_project
 exit 2
}
save_project
exit
''' % ((out / 'tile.pds').as_posix(), '\n'.join('add_design {' + p.as_posix() + '} -library work' for p in inputs), fdc.as_posix()))
    run = step(out, 'pds', [PDS, '-file', tcl], 600)
    text = (out / 'pds.log').read_text(errors='replace')
    resources = {}
    for key, pattern in [('lut', r'Total LUTs:\s+([\d.]+)'), ('lutram', r'LUTs as dram:\s+([\d.]+)'),
                         ('ff', r'Total Registers:\s+([\d.]+)'), ('drm', r'Total DRMs =\s+([\d.]+)'),
                         ('apm', r'Total APMs =\s+([\d.]+)')]:
        values = re.findall(pattern, text)
        if values:
            resources[key] = float(values[-1])
    complete = len(resources) == 5 and 'Process "Synthesize" done.' in text and not re.search(
        'Memory alloc failed|Cannot open specified data file|Program Error Out', text)
    vm = out / 'prj_tasks/syn_1/synthesize/vision_rowtile_syn.vm'
    mapping = mapped_counts(vm, 'vision_rowtile') if complete else None
    record = {'status': 'PASS_MODULE_SYNTHESIS_NOT_SOC_OR_PLACE' if complete else 'FAIL_MODULE_SYNTHESIS',
        'run': run, 'resources': resources, 'mapped': mapping, 'source_sha256': locked,
        'synthesis_source_sha256': {str(p): sha(p) for p in inputs + [fdc, tcl, out / 'silu.mem']},
        'complete': complete, 'functional_qualification': 'MODELSIM_VENDOR_AND_VERILATOR_MODULE_ONLY',
        'scope': 'A rowcache+B+MAC+post+output pack+logical transport, not a drop-in replacement of baseline Compute. Separate comparable arithmetic/memory mapping; no module subtraction claiming SoC savings.',
        'full74': 'NOT_RUN_REQUIRES_COMPLETE_GRAPH_ADAPTER', 'soc_place_route': 'NOT_RUN',
        'netlist': {'path': str(vm), 'sha256': sha(vm)} if complete else None}
    if mapping and (mapping['apm'] != resources['apm'] or mapping['drm'] != resources['drm']):
        raise RuntimeError('mapped primitive accounting mismatch')
    if complete:
        record['resource_screen'] = 'KEEP_MODULE_ONLY' if (resources['drm'] <= 80 and resources['apm'] <= 150 and resources['lut'] <= 18000) else 'REJECT_MODULE_RESOURCE_COST'
    write(OUT / 'SYNTHESIS.json', record)
    write(EVIDENCE / 'SYNTHESIS.json', record)
    for p in [out / 'pds.log', tcl, fdc]:
        shutil.copy2(p, EVIDENCE / p.name)
    # Full reports/netlists remain in the protected external experiment.
    # analyze.py exports the concise internal timing/critical-path excerpt.
    print({'status': record['status'], 'resources': resources, 'seconds': run['seconds']})


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['model', 'prepare', 'modelsim', 'verilator', 'synth'])
    parser.add_argument('--attempt', type=int, default=1)
    parser.add_argument('--fixtures', type=int, default=1)
    args = parser.parse_args()
    if args.fixtures != 1:
        FIXTURE_DIR = OUT / ('fixtures_r%d' % args.fixtures)
        FIXTURE_RECORD = OUT / ('FIXTURES_r%d.json' % args.fixtures)
    if args.stage == 'model': model()
    elif args.stage == 'prepare': prepare()
    elif args.stage == 'synth': synth()
    else: simulate(args.stage, args.attempt)
