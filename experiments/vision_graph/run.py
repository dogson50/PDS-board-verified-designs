"""Isolated Graph74 adaptation of the qualified M16 row-reuse module."""
import argparse
from datetime import datetime
import importlib.util
from pathlib import Path
import re
import shutil
import sys

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
spec = importlib.util.spec_from_file_location('rowtile', HERE.parent / 'vision_rowtile/run.py')
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
read, write, sha, step = base.read, base.write, base.sha, base.step
OUT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_graph_r1')
EVIDENCE = REPO / 'evidence/C10_VISION_GRAPH_20261030'
DATA = base.DATA
REVISION = 1


def graph_path(name):
    return OUT / (name if REVISION == 1 else name + '_v%d' % REVISION)


def vector_prepare():
    root = OUT / 'vector_fixtures'
    root.mkdir(parents=True, exist_ok=False)
    EVIDENCE.mkdir(exist_ok=True)
    graph = read(DATA / 'connected_graph.json')
    ref = (DATA / 'connected_reference.bin').read_bytes()
    tensors = {o['name']: o for o in graph['ops']}
    cases = []
    for o in graph['ops']:
        if o['kind'] == 1:
            continue
        groups = [0] if o['kind'] == 2 else [0, o['cout'] // 16 - 1]
        for group in groups:
            fixture = len(cases)
            length = o['bytes'] if o['kind'] == 2 else o['h'] * o['w'] * 16
            sgbytes = o['src_h'] * o['src_w'] * 16
            seg = o['source_views']['segments'][0]
            a = o['src'][0] + group * sgbytes
            b = o['src1']
            dst = o['dst'] + group * o['h'] * o['w'] * 16
            start = tensors[seg['tensor']]['gold_offset'] + (seg['offset'] + group) * sgbytes
            av = ref[start:start + (length if o['kind'] == 2 else sgbytes)]
            memory = {a + i: av[i:i + 16] for i in range(0, len(av), 16)}
            if o['kind'] == 2:
                sb = o['source1_view']['segments'][0]
                start = tensors[sb['tensor']]['gold_offset'] + sb['offset'] * sgbytes
                bv = ref[start:start + length]
                memory.update({b + i: bv[i:i + 16] for i in range(0, len(bv), 16)})
                scalar = bytes(max(-128, min(127, base.signed(x) + base.signed(y))) & 255 for x, y in zip(av, bv))
            else:
                scalar = bytearray(length)
                h, w = o['h'], o['w']
                for y in range(h):
                    for x in range(w):
                        for c in range(16):
                            if o['kind'] == 3:
                                value = max([base.signed(av[base.tileoff(yy, xx, c, h, w)])
                                    for yy in range(max(0, y - 2), min(h, y + 3))
                                    for xx in range(max(0, x - 2), min(w, x + 3))]) & 255
                            else:
                                value = av[base.tileoff(y // 2, x // 2, c, h // 2, w // 2)]
                            scalar[base.tileoff(y, x, c, h, w)] = value
            gold = ref[o['gold_offset'] + group * o['h'] * o['w'] * 16:][:length]
            if bytes(scalar) != gold:
                raise RuntimeError('independent vector semantics mismatch op%d group%d' % (o['id'], group))
            (root / ('vector_data_%d.hex' % fixture)).write_text(''.join('%08x %032x\n' % (a, int.from_bytes(v, 'little')) for a, v in sorted(memory.items())))
            (root / ('vector_expect_%d.hex' % fixture)).write_text(''.join('%08x %032x\n' % (dst + i, int.from_bytes(gold[i:i + 16], 'little')) for i in range(0, length, 16)))
            cases.append([fixture, o['kind'], o['h'], o['w'], o['src_w'], a, b, dst, length, fixture, o['id'], 0, 0])
    if len(cases) != 16:
        raise RuntimeError('unexpected vector fixtures')
    for fault in range(1, 6):
        c = cases[0][:]
        c[0], c[11] = 100 + fault, fault
        if fault == 3:
            c[5] |= 1
        cases.append(c)
    c = cases[0][:]
    c[0], c[12] = 106, 100
    cases.append(c)
    (root / 'vector_cases.hex').write_text(''.join(' '.join('%x' % v for v in c) + '\n' for c in cases))
    record = {'status': 'FROZEN_REAL_NONCONV_AND_INDEPENDENT_SCALAR_MATCH', 'cases': cases,
              'fixture_sha256': {str(p): sha(p) for p in root.iterdir()},
              'oracle_sha256': {str(DATA / p): sha(DATA / p) for p in ['connected_graph.json', 'connected_reference.bin']}}
    write(OUT / 'VECTOR_FIXTURES.json', record)
    write(EVIDENCE / 'VECTOR_FIXTURES.json', record)
    print({'fixtures': len(cases)})


def vector_sim(engine, attempt):
    fixtures = OUT / 'vector_fixtures'
    manifest = read(OUT / 'VECTOR_FIXTURES.json')
    for p, v in manifest['fixture_sha256'].items():
        if sha(Path(p)) != v:
            raise RuntimeError('fixture changed')
    out = OUT / ('vector_%s_r%d' % (engine, attempt))
    out.mkdir(exist_ok=False)
    src = [HERE / p for p in ['vision_vector_ops.sv', 'vector_compare.cpp', 'tb_vector.sv']]
    snapshot = out / 'source'
    snapshot.mkdir()
    for p in src:
        shutil.copy2(p, snapshot / p.name)
    sources = {str(p): sha(p) for p in snapshot.iterdir()}
    if engine == 'verilator':
        obj = '/tmp/c10-vision-graph-vector-r%d-obj' % attempt
        rows = [step(out, 'compile', ['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--cc', '--exe', '--build', '--assert',
            '-Wno-fatal', '-j', '2', '--top-module', 'vision_vector_ops', '-Mdir', obj, '-o', 'sim',
            '-CFLAGS', '-std=c++17 -O1', base.wsl(snapshot / 'vision_vector_ops.sv'), base.wsl(snapshot / 'vector_compare.cpp')], 180),
            step(out, 'simulate', ['wsl', '-d', 'Ubuntu-A', '--', 'timeout', '120s', obj + '/sim', base.wsl(fixtures)], 130)]
    else:
        ini = out / 'modelsim.ini'
        ini.write_text('[Library]\nwork = ' + (out / 'work').as_posix() + '\n')
        rows = [step(out, 'library', [base.MODELSIM / 'vlib.exe', 'work'], 30),
            step(out, 'compile', [base.MODELSIM / 'vlog.exe', '-sv', '-modelsimini', ini, snapshot / 'vision_vector_ops.sv', snapshot / 'tb_vector.sv'], 60),
            step(out, 'simulate', [base.MODELSIM / 'vsim.exe', '-batch', '-modelsimini', ini, '-onfinish', 'stop',
                'work.tb_vector', '+DATA=' + fixtures.as_posix(), '-do', base.result_gate('VECTOR_DIRECTED_PASS', out / 'qualification.done')], 180)]
    log = (out / 'simulate.log').read_text(errors='replace')
    if 'VECTOR_DIRECTED_PASS cases=22' not in log:
        raise RuntimeError('missing complete vector pass')
    markers = [re.search(r'VECTOR_(?:CASE_PASS|NEGATIVE_PASS|DIRECTED_PASS) .*', v).group(0)
               for v in log.splitlines() if re.search(r'VECTOR_(?:CASE_PASS|NEGATIVE_PASS|DIRECTED_PASS) .*', v)]
    result = {'status': 'PASS_MODULE_REAL_NONCONV_' + engine.upper(), 'source_sha256': sources,
              'fixture_manifest_sha256': sha(OUT / 'VECTOR_FIXTURES.json'), 'steps': rows, 'markers': markers,
              'scope': 'SINGLE_CLOCK_LOGICAL_TRANSPORT_NOT_CPU_SHARED_AXI_OR_BOARD'}
    write(EVIDENCE / ('VECTOR_%s_r%d.json' % (engine.upper(), attempt)), result)
    shutil.copy2(out / 'simulate.log', EVIDENCE / ('vector_%s_r%d.log' % (engine, attempt)))
    print({'status': result['status'], 'seconds': rows[-1]['seconds']})


def graph_prepare():
    root = graph_path('graph_fixtures')
    root.mkdir(exist_ok=False)
    graph = read(DATA / 'connected_graph.json')
    oracle = read(DATA / 'RAW_ORACLE.json')
    for name, key in [('full_raw_int32.bin', 'raw_sha256'), ('full_quant_reference.bin', 'quant_sha256')]:
        if sha(DATA / name) != oracle[key]:
            raise RuntimeError('oracle SHA mismatch')
    source = graph_path('graph_source')
    source.mkdir(exist_ok=False)
    config = ['module vision_graph_config(input wire[6:0]op, output reg[2:0]kind,',
        'output reg[15:0]h,w,sh,sw,cin,cout,output reg[4:0]shift,',
        'output reg kernel3,stride2,activation,compact,',
        'output reg[31:0]src,src1,dst,weight,bias,byte_count,src_group_bytes,dst_group_bytes);',
        'always@*begin', 'kind=0;h=0;w=0;sh=0;sw=0;cin=0;cout=0;shift=0;kernel3=0;stride2=0;activation=0;compact=0;',
        'src=0;src1=0;dst=0;weight=0;bias=0;byte_count=0;src_group_bytes=0;dst_group_bytes=0;', 'case(op)']
    mapping = ['module vision_graph_map(input wire[6:0]op,input wire[4:0]group,output reg[31:0]base);',
               'always@*begin base=0;case({op,group})']
    meta, ranges = [], set()
    for o in graph['ops']:
        values = dict(kind=o['kind'], h=o['h'], w=o['w'], sh=o['src_h'], sw=o['src_w'], cin=o['cin'], cout=o['cout'],
            shift=o['shift'], kernel3=int(o['k'] == 3), stride2=int(o['stride'] == 2), activation=o['activation'], compact=int(o['id'] == 0),
            src=o['src'][0], src1=o['src1'], dst=o['dst'], weight=o['weight'], bias=o['bias'], byte_count=o['bytes'],
            src_group_bytes=o['src_h'] * o['src_w'] * 16, dst_group_bytes=o['h'] * o['w'] * 16)
        config.append("7'd%d:begin %s end" % (o['id'], ''.join('%s=%d;' % p for p in values.items())))
        group = 0
        for seg in o['source_views']['segments']:
            for local in range(seg['groups']):
                address = seg['base'] + (seg['offset'] + local) * values['src_group_bytes']
                if address % 16 or address + values['src_group_bytes'] > 0x8000000:
                    raise RuntimeError('illegal model source')
                mapping.append("12'd%d:base=32'h%08x;" % (o['id'] * 32 + group, address))
                group += 1
        if group != (o['cin'] + 15) // 16:
            raise RuntimeError('Concat coverage mismatch')
        r = oracle['ops'][o['id']]
        meta.append([o['id'], o['kind'], o['h'], o['w'], o['cin'], o['cout'], o['dst'], o['bytes'],
                     o['gold_offset'], r.get('raw_offset', -1) & 0xffffffff, r.get('quant_offset', -1) & 0xffffffff, r.get('products', 0)])
        if o['kind'] == 1:
            for oc in range((o['cout'] + 15) // 16):
                for ic in range((o['cin'] + 15) // 16):
                    ranges.add((o['weight'] + oc * 0x20000 + ic * 4096, o['k'] * o['k'] * (o['cin'] if o['id'] == 0 else 16) * 16))
                ranges.add((o['bias'] + oc * 64, 64))
    config += ['default:begin end', 'endcase end endmodule']
    mapping += ['default:base=0;', 'endcase end endmodule']
    (source / 'vision_graph_config.sv').write_text('\n'.join(config) + '\n')
    (source / 'vision_graph_map.sv').write_text('\n'.join(mapping) + '\n')
    for name in ['vision_graph_kernel.sv', 'vision_rowtile_core.sv', 'vision_vector_ops.sv', 'vision_graph_sim.sv', 'graph_compare.cpp']:
        shutil.copy2(HERE / name, source / name)
    (root / 'ops.hex').write_text(''.join(' '.join('%x' % v for v in r) + '\n' for r in meta))
    (root / 'static_ranges.hex').write_text(''.join('%x %x\n' % r for r in sorted(ranges)))
    cfg = [(0x610, 0x01f53b00), (0x614, 0x020b1e00), (0x618, 0x00500050), (0x61c, 8),
           (0x620, 0x02161100), (0x624, 0x021b8c00), (0x628, 0x00280028), (0x62c, 16),
           (0x630, 0x021e4b00), (0x634, 0x021fac00), (0x638, 0x00140014), (0x63c, 32), (0x640, 26214)]
    (root / 'post_cfg.hex').write_text(''.join('%x %x\n' % r for r in cfg))
    post = read(DATA / 'connected_post_reference.json')
    expected = [(0x604, post['positions']), (0x674, post['pre_nms']), (0x678, post['candidates']),
                (0x67c, post['checksum']), (0x680, post['kept']), (0x69c, post['pairs']), (0x6a0, post['signature'])]
    (root / 'post_expected.hex').write_text(''.join('%x %x\n' % r for r in expected))
    (root / 'detections.hex').write_text(''.join(' '.join('%x' % v for v in [r['x1'], r['y1'], r['x2'], r['y2'], r['score'] | r['cls'] << 16, r['anchor']]) + '\n' for r in post['detections']))
    record = {'status': 'FROZEN_GRAPH74_STATIC_ROM_AND_ORACLE', 'source_sha256': {str(p): sha(p) for p in source.iterdir()},
        'fixture_sha256': {str(p): sha(p) for p in root.iterdir()},
        'model_sha256': {str(DATA / p): sha(DATA / p) for p in ['connected_graph.json', 'connected_model.hex', 'connected_reference.bin', 'RAW_ORACLE.json', 'full_raw_int32.bin', 'full_quant_reference.bin', 'connected_post_reference.json']},
        'scope': 'SIM_ONLY_TILE4_INPUT_AND_STATIC_MODEL_NO_INTERMEDIATE_PRELOAD'}
    write(graph_path('GRAPH_FIXTURES').with_suffix('.json'), record)
    write(EVIDENCE / ('GRAPH_FIXTURES_v%d.json' % REVISION), record)
    print({'status': record['status'], 'mapped_source_groups': sum((o['cin'] + 15) // 16 for o in graph['ops'])})


def graph_verilator(attempt):
    manifest_path = graph_path('GRAPH_FIXTURES').with_suffix('.json')
    manifest = read(manifest_path)
    for p, v in {**manifest['source_sha256'], **manifest['fixture_sha256'], **manifest['model_sha256']}.items():
        if sha(Path(p)) != v:
            raise RuntimeError('graph input changed: ' + p)
    out = OUT / ('graph_verilator_r%d' % attempt)
    out.mkdir(exist_ok=False)
    shutil.copy2(base.RTL / 'silu.mem', out / 'silu.mem')
    (out / 'rtl/post').mkdir(parents=True)
    for p in ['cy_exp.mem', 'cy_sigmoid.mem']:
        shutil.copy2(base.RTL / 'post' / p, out / 'rtl/post' / p)
    source = graph_path('graph_source')
    rtl = list(source.glob('*.sv')) + [base.RTL / p for p in ['bbl_mac2_s8_exact.sv', 'bbl_mac2_s8_apm.sv', 'p125_post_stream.sv',
        'bbl_npu_yolo_post_candidate.sv', 'post_dfl16_pipeline.sv', 'post_tile_ram128.sv']]
    obj = '/tmp/c10-vision-graph-r%d-obj' % attempt
    rows = [step(out, 'compile', ['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--cc', '--exe', '--build', '--assert',
        '-Wno-fatal', '--unroll-count', '1024', '--unroll-stmts', '100000', '-j', '2', '--top-module', 'vision_graph_sim', '-Mdir', obj, '-o', 'sim', '-CFLAGS', '-std=c++17 -O1',
        *[base.wsl(p) for p in rtl], base.wsl(source / 'graph_compare.cpp')], 300),
        step(out, 'simulate', ['wsl', '-d', 'Ubuntu-A', '--cd', base.wsl(out), '--', 'timeout', '900s', 'stdbuf', '-oL', '-eL',
            obj + '/sim', base.wsl(graph_path('graph_fixtures')), base.wsl(DATA)], 910)]
    log = (out / 'simulate.log').read_text(errors='replace')
    if 'GRAPH_FULL74_PASS ops=74 conv=63 detections=4' not in log or len(re.findall(r'^GRAPH_OP_PASS ', log, re.M)) != 74:
        raise RuntimeError('missing complete graph qualification')
    result = {'status': 'PASS_SIM_ONLY_NEW_ROWTILE_GRAPH74_REAL_POST', 'steps': rows,
        'input_manifest_sha256': sha(manifest_path), 'rtl_sha256': {str(p): sha(p) for p in rtl},
        'markers': [v for v in log.splitlines() if v.startswith('GRAPH_')],
        'scope': 'NO_CPU_SD_SHARED_AXI_CDC_SOC_PLACE_ROUTE_STA_OR_BOARD'}
    write(EVIDENCE / ('GRAPH_VERILATOR_r%d.json' % attempt), result)
    shutil.copy2(out / 'simulate.log', EVIDENCE / ('graph_verilator_r%d.log' % attempt))
    print({'status': result['status'], 'seconds': rows[-1]['seconds']})


def layer_prepare():
    root = graph_path('layer_fixtures')
    root.mkdir(exist_ok=False)
    graph = read(DATA / 'connected_graph.json')
    oracle = read(DATA / 'RAW_ORACLE.json')
    ref = (DATA / 'connected_reference.bin').read_bytes()
    raw = (DATA / 'full_raw_int32.bin').read_bytes()
    quant = (DATA / 'full_quant_reference.bin').read_bytes()
    tensors = {o['name']: o for o in graph['ops']}
    sparse = {int(a, 16): int(v, 16) for a, v in
              (line.split() for line in (DATA / 'connected_model.hex').read_text().splitlines() if line.strip())}
    cases = []
    for op in [6, 37, 73]:
        o = graph['ops'][op]
        mem = {}
        sgbytes = o['src_h'] * o['src_w'] * 16
        for seg in o['source_views']['segments']:
            start = 0 if seg['tensor'] == 'input' else tensors[seg['tensor']]['gold_offset']
            for g in range(seg['groups']):
                for off in range(0, sgbytes, 16):
                    a = seg['base'] + (seg['offset'] + g) * sgbytes + off
                    index = start + (seg['offset'] + g) * sgbytes + off
                    v = ref[index:index + 16]
                    mem[a] = int.from_bytes(v, 'little')
        for oc in range(o['cout'] // 16):
            for ic in range((o['cin'] + 15) // 16):
                for i in range(o['k'] * o['k'] * 16):
                    a = o['weight'] + oc * 0x20000 + ic * 4096 + i * 16
                    mem[a] = sparse.get(a, 0)
            for i in range(4):
                a = o['bias'] + oc * 64 + i * 16
                mem[a] = sparse.get(a, 0)
        (root / ('data_%d.hex' % op)).write_text(''.join('%08x %032x\n' % p for p in sorted(mem.items())))
        r = oracle['ops'][op]
        rows = []
        for off in range(0, o['bytes'], 16):
            av = ref[o['gold_offset'] + off:o['gold_offset'] + off + 16]
            qv = av if r['quant_offset'] < 0 else quant[r['quant_offset'] + off:r['quant_offset'] + off + 16]
            rv = raw[(r['raw_offset'] + off) * 4:(r['raw_offset'] + off + 16) * 4]
            rows.append('%08x %0128x %032x %032x\n' % (o['dst'] + off, int.from_bytes(rv, 'little'), int.from_bytes(qv, 'little'), int.from_bytes(av, 'little')))
        (root / ('expect_%d.hex' % op)).write_text(''.join(rows))
        cases.append([op, op, o['h'], o['w'], o['dst'], o['bytes'], 0])
    cases.append([75, 75, 0, 0, 0, 0, 1])
    for fault in [2, 4]:
        c = cases[0][:]
        c[0], c[-1] = 100 + fault, fault
        cases.append(c)
    (root / 'cases.hex').write_text(''.join(' '.join('%x' % v for v in c) + '\n' for c in cases))
    record = {'status': 'REAL_LAYER_BOUNDARIES_NOT_CONNECTED_FULL74', 'cases': cases,
              'sha256': {str(p): sha(p) for p in root.iterdir()}}
    write(EVIDENCE / ('LAYER_FIXTURES_v%d.json' % REVISION), record)
    print({'layer_cases': len(cases)})


def layer_modelsim(attempt):
    source = graph_path('graph_source')
    fixtures = graph_path('layer_fixtures')
    out = OUT / ('layer_modelsim_r%d' % attempt)
    out.mkdir(exist_ok=False)
    ini = out / 'modelsim.ini'
    ini.write_text('[Library]\nwork = ' + (out / 'work').as_posix() + '\n')
    shutil.copy2(base.RTL / 'silu.mem', out / 'silu.mem')
    shutil.copy2(HERE / 'tb_graph_directed.sv', out / 'tb_graph_directed.sv')
    sources = [p for p in source.glob('*.sv') if p.name != 'vision_graph_sim.sv'] + [base.RTL / p for p in
        ['bbl_mac2_s8_exact.sv', 'bbl_mac2_s8_apm.sv', 'p125_post_stream.sv']] + [base.VENDOR / 'GTP_APM_E2.v', base.VENDOR / 'GTP_GRS.v', out / 'tb_graph_directed.sv']
    rows = [step(out, 'library', [base.MODELSIM / 'vlib.exe', 'work'], 30),
        step(out, 'compile', [base.MODELSIM / 'vlog.exe', '-sv', '-modelsimini', ini, *sources], 90),
        step(out, 'simulate', [base.MODELSIM / 'vsim.exe', '-batch', '-modelsimini', ini, '-onfinish', 'stop',
            'work.tb_graph_directed', '+DATA=' + fixtures.as_posix(), '-do', base.result_gate('GRAPH_LAYER_DIRECTED_PASS', out / 'qualification.done')], 240)]
    log = (out / 'simulate.log').read_text(errors='replace')
    if 'GRAPH_LAYER_DIRECTED_PASS cases=6' not in log:
        raise RuntimeError('missing full ModelSim layer qualification')
    result = {'status': 'PASS_MODELSIM_VENDOR_GRAPH_LAYER_AND_ERRORS', 'steps': rows,
        'source_sha256': {str(p): sha(p) for p in sources},
        'markers': [v for v in log.splitlines() if 'GRAPH_LAYER_' in v],
        'scope': 'LAYER_BOUNDARY_NOT_MODELSIM_CONNECTED_FULL74'}
    write(EVIDENCE / ('LAYER_MODELSIM_r%d.json' % attempt), result)
    shutil.copy2(out / 'simulate.log', EVIDENCE / ('layer_modelsim_r%d.log' % attempt))
    print({'status': result['status'], 'seconds': rows[-1]['seconds']})


def graph_synth(attempt, extract_only=False):
    full = read(EVIDENCE / 'GRAPH_VERILATOR_r3.json')
    layers = read(EVIDENCE / 'LAYER_MODELSIM_r1.json')
    if not full['status'].startswith('PASS_') or not layers['status'].startswith('PASS_'):
        raise RuntimeError('functional gate missing')
    source = graph_path('graph_source')
    for p in source.glob('*.sv'):
        if p.name != 'vision_graph_sim.sv' and full['rtl_sha256'][str(p)] != sha(p):
            raise RuntimeError('qualified source changed')
    out = OUT / ('graph_synth_r%d' % attempt)
    out.mkdir(exist_ok=extract_only)
    fdc = out / 'npu50.fdc'
    fdc.write_text('create_clock -name npu_clk_50 -period 20 [get_ports clock]\n')
    shutil.copy2(base.RTL / 'silu.mem', out / 'silu.mem')
    sources = [p for p in source.glob('*.sv') if p.name != 'vision_graph_sim.sv'] + [base.RTL / p for p in
        ['bbl_mac2_s8_exact.sv', 'bbl_mac2_s8_apm.sv', 'p125_post_stream.sv']]
    core = out / 'vision_rowtile_core.sv'
    core.write_text((source / core.name).read_text().replace('parameter LUT_FILE="silu.mem"',
        'parameter LUT_FILE="' + (out / 'silu.mem').as_posix() + '"'))
    sources = [core if p.name == core.name else p for p in sources]
    tcl = out / 'run.tcl'
    tcl.write_text('''create_project {%s} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
%s
add_constraint {%s}
set_option -options {top_module vision_graph_kernel top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
if {[catch {wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 9} message]} {
 puts "GRAPH_MODULE_BUDGET_STOP $message"
 catch {stop_flow -all}
 save_project
 exit 2
}
save_project
exit
''' % ((out / 'graph.pds').as_posix(), '\n'.join('add_design {' + p.as_posix() + '} -library work' for p in sources), fdc.as_posix()))
    run = read(out / 'pds.json') if extract_only else step(out, 'pds', [base.PDS, '-file', tcl], 600)
    if run['exit_code'] != 0:
        raise RuntimeError('PDS process did not complete cleanly')
    log = (out / 'pds.log').read_text(errors='replace')
    resources = {}
    for k, pattern in [('lut', r'Total LUTs:\s+([\d.]+)'), ('ff', r'Total Registers:\s+([\d.]+)'),
        ('lutram', r'LUTs as dram:\s+([\d.]+)'), ('drm', r'Total DRMs =\s+([\d.]+)'), ('apm', r'Total APMs =\s+([\d.]+)')]:
        values = re.findall(pattern, log)
        if values:
            resources[k] = float(values[-1])
    if len(resources) != 5 or 'Process "Synthesize" done.' not in log or re.search('Cannot open specified data file|Memory alloc failed|Program Error Out', log):
        raise RuntimeError('incomplete PDS graph synthesis')
    vm = out / 'prj_tasks/syn_1/synthesize/vision_graph_kernel_syn.vm'
    snr = vm.parent / 'vision_graph_kernel.snr'
    result = {'status': 'PASS_GRAPH_KERNEL_PDS_NOT_SOC', 'resources': resources, 'run': run,
        'mapping': base.mapped_counts(vm, 'vision_graph_kernel'),
        'source_sha256': {str(p): sha(p) for p in sources + [fdc, tcl, out / 'silu.mem']},
        'netlist': {'path': str(vm), 'sha256': sha(vm)}, 'report': {'path': str(snr), 'sha256': sha(snr)},
        'scope': 'INCLUDES_GRAPH_ROM_VECTOR_AND_TILE_EXCLUDES_POST_CPU_CDC_NATIVE_DMA_AND_ALL_SOC_PERIPHERALS'}
    write(EVIDENCE / ('GRAPH_SYNTHESIS_r%d.json' % attempt), result)
    shutil.copy2(out / 'pds.log', EVIDENCE / ('graph_synth_r%d.log' % attempt))
    print({'status': result['status'], 'resources': resources, 'seconds': run['seconds']})


def summarize():
    manifest = read(graph_path('GRAPH_FIXTURES').with_suffix('.json'))
    for p, expected in {**manifest['source_sha256'], **manifest['fixture_sha256'], **manifest['model_sha256']}.items():
        if sha(Path(p)) != expected:
            raise RuntimeError('post-run identity mismatch: ' + p)
    modelsim = read(EVIDENCE / 'VECTOR_MODELSIM_r1.json')
    verilator = read(EVIDENCE / 'VECTOR_VERILATOR_r1.json')
    if modelsim['markers'] != verilator['markers']:
        raise RuntimeError('nonconv cross-tool marker mismatch')
    full = read(EVIDENCE / 'GRAPH_VERILATOR_r3.json')
    synth = read(EVIDENCE / 'GRAPH_SYNTHESIS_r1.json')
    marker = next(v for v in full['markers'] if v.startswith('GRAPH_FULL74_PASS '))
    metrics = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', marker)}
    spec = importlib.util.spec_from_file_location('pareto', HERE.parent / 'vision_rowtile_pareto/run.py')
    pareto = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(pareto)
    snr = Path(synth['report']['path'])
    timing = pareto.timing_summary(snr.read_text())
    text = Path(synth['netlist']['path']).read_text()
    ram = []
    for match in re.finditer(r'(GTP_DRM\w+)\s*/\*\s*(.*?)\s*\*/\s*#\((.*?)\)\s+(\\\S+|\w+)\s*\((.*?)\);', text, re.S):
        kind, original, params, name, ports = match.groups()
        ram.append({'primitive': kind, 'original': original, 'instance': name,
            'parameters': {k: v for k, v in re.findall(r'\.(\w+)\s*\(([^)]+)\)', params) if not k.startswith('INIT')},
            'ports': {k: v.strip() for k, v in re.findall(r'\.(\w+)\s*\((.*?)\)(?:,|\s*$)', ports, re.M | re.S)
                if k in ['CLKA', 'CLKB', 'CEA', 'CEB', 'WEA', 'WEB', 'ADDRA', 'ADDRB']}})
    write(EVIDENCE / 'GRAPH_RAM_MAPPING.json', {'netlist_sha256': synth['netlist']['sha256'], 'instances': ram})
    out = OUT / 'graph_synth_r1'
    artifacts = [p for p in (out / 'prj_tasks/syn_1/synthesize').iterdir() if p.suffix in ['.vm', '.adf', '.snr', '.netlist']]
    result = {'updated_at': datetime.now().astimezone().isoformat(), 'decision': 'KEEP_GRAPH_KERNEL_INCOMPLETE_SOC',
        'full_graph': metrics, 'scope': full['scope'], 'resources': synth['resources'], 'synthesis_timing_estimate': timing,
        'module_seconds': synth['run']['seconds'], 'full_graph_wall_seconds': full['steps'][-1]['seconds'],
        'arithmetic_checks_per_raw_quant_activation': metrics['raw_words'] * 16,
        'frame_seconds_at_50mhz_logical_model_only': metrics['cycles'] / 50000000,
        'mac_utilization_including_logical_transport_and_post': 4371456000 / (metrics['cycles'] * 256),
        'first_failure': {'op': 37, 'reason': '1x1 384ch rowstride72 exceeds old8row512 capacity; no numerical output',
            'fix': '1x1 uses4row ring, no cross-row consumers; 3x3 retains8rows and physical depth unchanged',
            'source_r1_manifest': str(EVIDENCE / 'GRAPH_FIXTURES.json')},
        'preserved_first_failures': {str(p): sha(p) for folder in ['graph_verilator_r1', 'graph_verilator_r2']
            for p in (OUT / folder).glob('*.json')},
        'source_manifest_sha256': sha(graph_path('GRAPH_FIXTURES').with_suffix('.json')),
        'full_graph_evidence_sha256': sha(EVIDENCE / 'GRAPH_VERILATOR_r3.json'),
        'external_artifacts': {str(p): sha(p) for p in artifacts},
        'soc_ppa_place_route_sta_board': 'NOT_RUN_NO_INHERITANCE',
        'next': 'PRODUCTION_MMIO_NATIVE_DMA_CDC_AND_RAW_CAMERA_INGRESS_ADAPTATION'}
    write(EVIDENCE / 'RESULT.json', result)
    print({k: result[k] for k in ['decision', 'full_graph', 'resources', 'synthesis_timing_estimate']})


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['vector-prepare', 'vector-verilator', 'vector-modelsim', 'graph-prepare', 'graph-verilator', 'layer-prepare', 'layer-modelsim', 'graph-synth', 'graph-extract', 'summary'])
    parser.add_argument('--attempt', type=int, default=1)
    parser.add_argument('--revision', type=int, default=1)
    args = parser.parse_args()
    REVISION = args.revision
    if args.stage == 'summary':
        summarize()
    elif args.stage == 'layer-prepare':
        layer_prepare()
    elif args.stage == 'layer-modelsim':
        layer_modelsim(args.attempt)
    elif args.stage in ['graph-synth', 'graph-extract']:
        graph_synth(args.attempt, args.stage == 'graph-extract')
    elif args.stage == 'graph-prepare':
        graph_prepare()
    elif args.stage == 'graph-verilator':
        graph_verilator(args.attempt)
    elif args.stage == 'vector-prepare':
        vector_prepare()
    else:
        vector_sim(args.stage.split('-')[1], args.attempt)
