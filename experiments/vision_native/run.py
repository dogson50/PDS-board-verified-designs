"""Native DMA adaptation; never alters production sources or existing evidence."""
import argparse
import importlib.util
from pathlib import Path
import re
import shutil
import json

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
spec = importlib.util.spec_from_file_location('graph', HERE.parent / 'vision_graph/run.py')
graph = importlib.util.module_from_spec(spec)
spec.loader.exec_module(graph)
base = graph.base
read, write, sha, step = graph.read, graph.write, graph.sha, graph.step
OUT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_native_r1')
EVIDENCE = REPO / 'evidence/C10_VISION_NATIVE_20261030'
PROJECT = REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/project'


def ddr_sources():
    return [PROJECT / 'imports/b044/ddr' / p for p in ['DMA4DDR_ctrl_v1.v', 'uiFDMA.v', 'WFIFOdma_v1.v',
        'RFIFOdma_v1.v', 'sfifo.v', 'dma_stream_packer.v', 'uisetvbuf.v', 'WFIFO_VIDEO.v', 'RFIFO_VIDEO.v']]


def compatible_writer(snapshot):
    original = base.RTL / 'p125_mirror_writeback.sv'
    text = original.read_text()
    if text.count('logic failed;') != 1 or text.count(' wire ack_space,ack_put;') != 1:
        raise RuntimeError('writer declaration order anchor changed')
    normalized = text.replace('logic failed;', '').replace(' wire ack_space,ack_put;', ' logic failed;\n wire ack_space,ack_put;')
    if normalized.replace(' logic failed;\n', '').replace('logic failed;', '') != text.replace('logic failed;', ''):
        raise RuntimeError('declaration-only normalization changed executable text')
    target = snapshot / original.name
    target.write_text(normalized)
    write(snapshot / 'DECLARATION_ORDER.json', {'reason': 'ModelSim2020.4 creates implicit failed net at earlier instance, then rejects later logic declaration',
        'change': 'move one existing declaration before its first use, identical for all tools; no expression or state changed',
        'original': str(original), 'original_sha256': sha(original), 'normalized_sha256': sha(target)})
    return target


def bridge(engine, attempt):
    out = OUT / ('bridge_%s_r%d' % (engine, attempt))
    out.mkdir(parents=True, exist_ok=False)
    EVIDENCE.mkdir(exist_ok=True)
    snapshot = out / 'source'
    snapshot.mkdir()
    for name in ['vision_write_bridge.sv', 'tb_write_bridge.sv']:
        shutil.copy2(HERE / name, snapshot / name)
    sources = [snapshot / p for p in ['vision_write_bridge.sv', 'tb_write_bridge.sv']] + [compatible_writer(snapshot)] + [base.RTL / p for p in
        ['axi_cdc_channel.sv', 'async_fifo_gray.sv']] + ddr_sources() + [PROJECT / 'snapshot/npu/tests/shared_dma_fixture.sv']
    locked = {str(p): sha(p) for p in sources}
    if engine == 'modelsim':
        ini = out / 'modelsim.ini'
        ini.write_text('[Library]\nwork = ' + (out / 'work').as_posix() + '\n')
        rows = [step(out, 'library', [base.MODELSIM / 'vlib.exe', 'work'], 30),
            step(out, 'compile', [base.MODELSIM / 'vlog.exe', '-sv', '-modelsimini', ini, *sources], 90),
            step(out, 'simulate', [base.MODELSIM / 'vsim.exe', '-batch', '-modelsimini', ini, '-onfinish', 'stop',
                'work.tb_write_bridge', '-do', base.result_gate('VISION_WRITE_BRIDGE_PASS', out / 'qualification.done')], 60)]
    else:
        obj = '/tmp/c10-vision-native-bridge-r%d-obj' % attempt
        rows = [step(out, 'compile', ['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--binary', '--timing', '--assert',
            '-Wno-fatal', '-j', '2', '--top-module', 'tb_write_bridge', '-Mdir', obj, '-o', 'sim', *[base.wsl(p) for p in sources]], 180),
            step(out, 'simulate', ['wsl', '-d', 'Ubuntu-A', '--cd', base.wsl(out), '--', 'timeout', '30s', obj + '/sim'], 40)]
    log = (out / 'simulate.log').read_text(errors='replace')
    if not all(v in log for v in ['VISION_WRITE_NORMAL_PASS', 'VISION_WRITE_BRESP_PASS', 'VISION_WRITE_BRIDGE_PASS']):
        raise RuntimeError('missing real DDR/B/Fence/CRC qualification')
    if locked != {str(p): sha(p) for p in sources}:
        raise RuntimeError('source changed during verification')
    result = {'status': 'PASS_NATIVE_WRITE_BRIDGE_REAL_DMA_AXI_DDR_' + engine.upper(), 'steps': rows,
        'source_sha256': locked, 'markers': [m.group(1) for line in log.splitlines() for m in [re.fullmatch(r'(?:# )?(VISION_WRITE_[A-Z_]+(?: [a-zA-Z0-9_= ]+)?)', line.strip())] if m],
        'scope': 'TWO_CLOCK_DMA4DDR_AXI_DDR_MODEL_NOT_FULL_GRAPH_CPU_SD_OR_BOARD'}
    write(EVIDENCE / ('BRIDGE_%s_r%d.json' % (engine.upper(), attempt)), result)
    shutil.copy2(out / 'simulate.log', EVIDENCE / ('bridge_%s_r%d.log' % (engine, attempt)))
    print({'status': result['status'], 'seconds': rows[-1]['seconds']})


def native_sources(snapshot):
    for name in ['vision_soc_endpoint.sv', 'vision_write_bridge.sv', 'native_compare.cpp']:
        shutil.copy2(HERE / name, snapshot / name)
    for name in ['vision_graph_kernel.sv', 'vision_rowtile_core.sv', 'vision_vector_ops.sv']:
        shutil.copy2(HERE.parent / 'vision_graph' / name, snapshot / name)
    for name in ['vision_graph_config.sv', 'vision_graph_map.sv']:
        shutil.copy2(graph.OUT / 'graph_source_v2' / name, snapshot / name)
    # Reuse only the production DMA wiring; the old fixture's small aliased RAM
    # is deliberately absent. Full-address independent AXI storage is in C++.
    fixture = (PROJECT / 'snapshot/npu/tests/shared_dma_fixture.sv').read_text()
    instance = fixture[fixture.index(' DMA4DDR_ctrl_v1 #'):fixture.index(' // A byte-addressed')]
    for name in ['c1_addr', 'c1_words', 'c1_start', 'c1_valid', 'c1_data', 'c1_strb',
                 'c2_addr', 'c2_words', 'c2_start', 'c2_valid', 'c2_data', 'c2_strb',
                 'cr_addr', 'cr_words', 'cr_start', 'cr_ready']:
        instance = re.sub(r'\b' + name + r'\b', "32'd0", instance)
    for name in ['c1_ready', 'c1_done', 'c1_error', 'c2_ready', 'c2_done', 'c2_error', 'cr_data', 'cr_valid', 'cr_last']:
        instance = re.sub(r'\b' + name + r'\b', '', instance)
    instance = instance.replace('W2_DEPTH', '256')
    endpoint = (snapshot / 'vision_soc_endpoint.sv').read_text()
    ports = endpoint[endpoint.index(' input wire clk'):endpoint.index('\n);')]
    # The external native wires are internal to the wrapper; preserve endpoint
    # port names so the actual integration ABI is compiled without adapters.
    start, end = ports.index(' output wire nw_req_o'), ports.index(' output reg op0_visible')
    native_ports = ports[start:end]
    internal = native_ports.replace('input wire', 'wire').replace('output wire', 'wire')
    internal = internal.replace(',wire', ';wire').replace(',\n', ';\n').rstrip(',\n') + ';\n'
    public = ports[:start] + ports[end:]
    public = public.replace('output reg', 'output wire')
    axi = '''output wire[29:0]awaddr,araddr,output wire[7:0]awid,arid,awlen,arlen,
 output wire[2:0]awsize,arsize,output wire[1:0]awburst,arburst,
 output wire awvalid,arvalid,wvalid,wlast,bready,rready,
 input wire awready,arready,wready,bvalid,rvalid,rlast,
 input wire[1:0]bresp,rresp,output wire[255:0]wdata,output wire[31:0]wstrb,input wire[255:0]rdata'''
    (snapshot / 'vision_native_sim.sv').write_text('module vision_native_sim(\n' + public + ',\n' + axi + '\n);\n' + internal +
        'p125_graph74_cpu_endpoint endpoint(.*);\n' + instance + '\nendmodule\n')
    rtl_names = ['bbl_mac2_s8_exact.sv', 'bbl_mac2_s8_apm.sv', 'p125_post_stream.sv',
        'bbl_npu_yolo_post_candidate.sv', 'post_dfl16_pipeline.sv', 'post_tile_ram128.sv',
        'p125_unified_tagged_read_engine.sv', 'p125_camera_reader.sv', 'p125_frozen_ingress.sv',
        'p125_ingress_mirrors.sv', 'axi_cdc_channel.sv', 'async_fifo_gray.sv']
    return list(snapshot.glob('*.sv')) + [compatible_writer(snapshot)] + [base.RTL / n for n in rtl_names] + [PROJECT / 'snapshot/npu/integration/npu_mmio_cdc.sv'] + ddr_sources()


def native(attempt, compile_only=False):
    out = OUT / ('native_r%d' % attempt)
    out.mkdir(parents=True, exist_ok=False)
    snapshot = out / 'source'
    snapshot.mkdir()
    sources = native_sources(snapshot)
    locked = {str(p): sha(p) for p in sources + [snapshot / 'native_compare.cpp']}
    write(out / 'INPUTS.json', locked)
    shutil.copy2(base.RTL / 'silu.mem', out / 'silu.mem')
    (out / 'rtl/post').mkdir(parents=True)
    for name in ['cy_exp.mem', 'cy_sigmoid.mem']:
        shutil.copy2(base.RTL / 'post' / name, out / 'rtl/post' / name)
    obj = '/tmp/c10-vision-native-r%d-obj' % attempt
    rows = [step(out, 'compile', ['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--cc', '--exe', '--build', '--assert',
        '-Wno-fatal', '--unroll-count', '1024', '--unroll-stmts', '100000', '-j', '2', '--top-module', 'vision_native_sim',
        '-Mdir', obj, '-o', 'sim', '-CFLAGS', '-std=c++17 -O1', *[base.wsl(p) for p in sources], base.wsl(snapshot / 'native_compare.cpp')], 240)]
    write(out / 'COMPILED.json', {'steps': rows, 'inputs': locked, 'object': obj})
    if not compile_only:
        native_execute(attempt)


def native_execute(attempt):
    out = OUT / ('native_r%d' % attempt)
    manifest = read(out / 'COMPILED.json')
    for p, expected in manifest['inputs'].items():
        if sha(Path(p)) != expected:
            raise RuntimeError('source changed since compile: ' + p)
    for fault in [1, 2, 0]:
        row = step(out, 'simulate_fault%d' % fault, ['wsl', '-d', 'Ubuntu-A', '--cd', base.wsl(out), '--',
            'timeout', '600s', manifest['object'] + '/sim', base.wsl(graph.OUT / 'graph_fixtures_v2'), base.wsl(graph.DATA), str(fault)], 610)
        log = out / ('simulate_fault%d.log' % fault)
        text = log.read_text(errors='replace')
        required = 'NATIVE_FULL74_PASS ops=74 conv=63 detections=4' if not fault else 'NATIVE_FAULT_PASS mode=%d' % fault
        if required not in text:
            raise RuntimeError('missing native qualification')
        write(EVIDENCE / ('NATIVE_r%d_fault%d.json' % (attempt, fault)), {'status': 'PASS_RTL_NATIVE_DMA_AXI_DDR' if not fault else 'PASS_FAIL_CLOSED',
            'scope': 'SIM_ONLY_RAW_CAMERA_STATIC_MODEL_MMIO_NOT_CPU_SD_OR_BOARD', 'steps': [row],
            'inputs': manifest['inputs'], 'log': str(log), 'log_sha256': sha(log)})


def declaration_compatible(source, out):
    text = original = source.read_text()
    moved = []
    if source.name == 'p125_unified_tagged_read_engine.sv':
        declarations = ['logic[31:0]execute_addr,execute_base,prepared_addr;']
        anchor = ' assign nr_req='
    elif source.name == 'bbl_npu_yolo_post_candidate.sv':
        declarations = ['reg [183:0] cand_store_data_w;', 'reg det_store_we_w;',
            'integer x1_q8_w,y1_q8_w,x2_q8_w,y2_q8_w;']
        anchor = '    wire cand_store_we_w='
        for name in ['cand_prev_record_w', 'det_store_data_w']:
            pattern = r'wire \[183:0\] ' + name + r'=([^;]+);'
            match = re.search(pattern, text)
            if not match:
                raise RuntimeError('declaration anchor: ' + name)
            before, after = match.group(0), 'assign ' + name + '=' + match.group(1) + ';'
            text = text.replace(before, after)
            moved.append((before, after))
            declarations.append('wire [183:0] ' + name + ';')
    else:
        return source
    for decl in declarations:
        if decl.startswith('wire [183:0] '):
            continue
        if text.count(decl) != 1:
            raise RuntimeError('declaration not unique: ' + decl)
        text = text.replace(decl, '')
    position = text.index(anchor)
    insertion = '\n'.join(declarations) + '\n'
    text = text[:position] + insertion + text[position:]
    target = out / source.name
    target.write_text(text)
    write(out / (source.stem + '_DECLARATIONS.json'), {'original': str(source), 'original_sha256': sha(source),
        'normalized_sha256': sha(target), 'moved_declarations': declarations, 'wire_declaration_assign_to_continuous_assign': moved,
        'semantic_scope': 'only declaration order and equivalent continuous assign syntax; no expression, clock, reset or state change'})
    return target


def control(engine, attempt):
    out = OUT / ('control_%s_r%d' % (engine, attempt))
    out.mkdir(parents=True, exist_ok=False)
    src = OUT / 'native_r3/source'
    sources = [p for p in src.glob('*.sv') if p.name != 'vision_native_sim.sv']
    sources += [base.RTL / n for n in ['bbl_mac2_s8_exact.sv', 'bbl_mac2_s8_apm.sv', 'p125_post_stream.sv',
        'bbl_npu_yolo_post_candidate.sv', 'post_dfl16_pipeline.sv', 'post_tile_ram128.sv',
        'p125_unified_tagged_read_engine.sv', 'p125_camera_reader.sv', 'p125_frozen_ingress.sv',
        'p125_ingress_mirrors.sv', 'axi_cdc_channel.sv', 'async_fifo_gray.sv']]
    sources += [PROJECT / 'snapshot/npu/integration/npu_mmio_cdc.sv']
    shutil.copy2(HERE / 'tb_control.sv', out / 'tb_control.sv')
    sources += [out / 'tb_control.sv']
    sources = [declaration_compatible(p, out) for p in sources]
    shutil.copy2(base.RTL / 'silu.mem', out / 'silu.mem')
    (out / 'rtl/post').mkdir(parents=True)
    for name in ['cy_exp.mem', 'cy_sigmoid.mem']:
        shutil.copy2(base.RTL / 'post' / name, out / 'rtl/post' / name)
    if engine == 'modelsim':
        sources += [base.VENDOR / n for n in ['GTP_APM_E2.v', 'GTP_GRS.v']]
        ini = out / 'modelsim.ini'
        ini.write_text('[Library]\nwork = ' + (out / 'work').as_posix() + '\n')
        rows = [step(out, 'library', [base.MODELSIM / 'vlib.exe', 'work'], 30),
            step(out, 'compile', [base.MODELSIM / 'vlog.exe', '-sv', '-modelsimini', ini, *sources], 90),
            step(out, 'simulate', [base.MODELSIM / 'vsim.exe', '-batch', '-modelsimini', ini, '-onfinish', 'stop',
                'work.tb_control', '-do', base.result_gate('NATIVE_CONTROL_PASS', out / 'qualification.done')], 60)]
    else:
        obj = '/tmp/c10-vision-control-r%d-obj' % attempt
        rows = [step(out, 'compile', ['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--binary', '--timing', '--assert',
            '-Wno-fatal', '--unroll-count', '1024', '--unroll-stmts', '100000', '-j', '2', '--top-module', 'tb_control',
            '-Mdir', obj, '-o', 'sim', *[base.wsl(p) for p in sources]], 180),
            step(out, 'simulate', ['wsl', '-d', 'Ubuntu-A', '--cd', base.wsl(out), '--', 'timeout', '30s', obj + '/sim'], 40)]
    log = (out / 'simulate.log').read_text(errors='replace')
    markers = [m.group(1) for line in log.splitlines() for m in [re.fullmatch(r'(?:# )?(NATIVE_CONTROL_[A-Z_]+(?: cases=4)?)', line.strip())] if m]
    if not any(m == 'NATIVE_CONTROL_PASS cases=4' for m in markers):
        raise RuntimeError('control qualification missing')
    write(EVIDENCE / ('CONTROL_%s_r%d.json' % (engine.upper(), attempt)), {'status': 'PASS_CDC_MMIO_FAIL_CLOSED_RESET',
        'sources': {str(p): sha(p) for p in sources}, 'steps': rows, 'markers': markers})


def module_synth():
    qualified = read(EVIDENCE / 'NATIVE_r3_fault0.json')
    if qualified['status'] != 'PASS_RTL_NATIVE_DMA_AXI_DDR':
        raise RuntimeError('native graph gate')
    a, b = [read(EVIDENCE / ('CONTROL_%s_r3.json' % name)) for name in ['MODELSIM', 'VERILATOR']]
    if a['markers'] != b['markers']:
        raise RuntimeError('control cross-tool gate')
    for p, expected in qualified['inputs'].items():
        if sha(Path(p)) != expected:
            raise RuntimeError('qualified native source changed')
    out = OUT / 'endpoint_synth_r1'
    out.mkdir(exist_ok=False)
    fdc = out / 'clocks.fdc'
    fdc.write_text('create_clock -name ui_clk_125 -period 8 [get_ports clk]\ncreate_clock -name npu_clk_50 -period 20 [get_ports npu_clk]\n')
    sources = [Path(p) for p in qualified['inputs'] if p.endswith(('.sv', '.v')) and not p.endswith('vision_native_sim.sv') and '/ddr/' not in p.replace('\\', '/')]
    # Production ROMs are bound to immutable absolute copies, not cwd guesses.
    for name in ['silu.mem', 'cy_exp.mem', 'cy_sigmoid.mem']:
        source = base.RTL / ('post/' if name != 'silu.mem' else '') / name
        shutil.copy2(source, out / name)
    bound = []
    for p in sources:
        text = p.read_text()
        for literal, name in [('"silu.mem"', 'silu.mem'), ('"rtl/post/cy_exp.mem"', 'cy_exp.mem'), ('"rtl/post/cy_sigmoid.mem"', 'cy_sigmoid.mem')]:
            text = text.replace(literal, '"' + (out / name).as_posix() + '"')
        if text != p.read_text():
            local = out / p.name
            local.write_text(text)
            bound.append(local)
        else:
            bound.append(p)
    tcl = out / 'run.tcl'
    tcl.write_text('''create_project {%s} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
%s
add_constraint {%s}
set_option -options {top_module p125_graph74_cpu_endpoint top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
if {[catch {wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 9} message]} {
 puts "NATIVE_MODULE_BUDGET_STOP $message"
 catch {stop_flow -all}
 save_project
 exit 2
}
save_project
exit
''' % ((out / 'native.pds').as_posix(), '\n'.join('add_design {' + p.as_posix() + '} -library work' for p in bound), fdc.as_posix()))
    row = step(out, 'pds', [base.PDS, '-file', tcl], 600)
    log = (out / 'pds.log').read_text(errors='replace')
    values = resource_values(log)
    vm = out / 'prj_tasks/syn_1/synthesize/p125_graph74_cpu_endpoint_syn.vm'
    snr = vm.parent / 'p125_graph74_cpu_endpoint.snr'
    write(EVIDENCE / 'ENDPOINT_SYNTHESIS.json', {'status': 'PASS_PDS_NATIVE_ENDPOINT_NOT_SOC', 'resources': values, 'step': row,
        'sources': {str(p): sha(p) for p in bound + [tcl, fdc]}, 'functional_result_sha256': sha(EVIDENCE / 'NATIVE_r3_fault0.json'),
        'vm': {'path': str(vm), 'sha256': sha(vm)}, 'snr': {'path': str(snr), 'sha256': sha(snr)},
        'mapping': base.mapped_counts(vm, 'p125_graph74_cpu_endpoint')})
    print(values)


def resource_values(log):
    values = {}
    for name, pattern in [('lut', r'Total LUTs:\s+([\d.]+)'), ('ff', r'Total Registers:\s+([\d.]+)'), ('lutram', r'LUTs as dram:\s+([\d.]+)'), ('drm', r'Total DRMs =\s+([\d.]+)'), ('apm', r'Total APMs =\s+([\d.]+)')]:
        found = re.findall(pattern, log)
        if found:
            values[name] = float(found[-1])
    if len(values) != 5 or 'Process "Synthesize" done.' not in log or re.search('Cannot open specified data file|Memory alloc failed|Program Error Out', log):
        raise RuntimeError('PDS mapping incomplete or initialization failed')
    return values


def firmware():
    out = OUT / 'firmware_r2'
    out.mkdir(exist_ok=False)
    source = npu_service = PROJECT.parent / 'software/npu_service.c'
    text = original = source.read_text()
    for before, after in [('#define C10_ID UINT32_C(0x50313700)', '#define C10_ID UINT32_C(0x50313701)'),
                          ('npu_read(0x020) != 1024u', 'npu_read(0x020) != 256u')]:
        if text.count(before) != 1:
            raise RuntimeError('isolated firmware compatibility anchor')
        text = text.replace(before, after)
    target = out / 'npu_service.c'
    target.write_text(text)
    import difflib
    (out / 'firmware.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True), text.splitlines(True),
        fromfile='production_c10', tofile='isolated_rowtile_native')))
    template = REPO / 'tests/c10_payload_host/build_firmware_wsl.sh'
    script = template.read_text().replace('ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"', 'ROOT="' + base.wsl(REPO) + '"')
    if script.count('"${SW}/npu_service.c"') != 1:
        raise RuntimeError('firmware source anchor')
    script = script.replace('"${SW}/npu_service.c"', '"' + base.wsl(target) + '"')
    build = out / 'build.sh'
    build.write_bytes(script.replace('\r\n', '\n').encode('utf-8'))
    row = step(out, 'build', ['wsl', '-d', 'Ubuntu-A', '--', 'env', 'C10_FIRMWARE_OUT=' + base.wsl(out / 'image'),
        'C10_RUN_MODE=GOLDEN_TEST', 'C10_SIM_ONLY_PRELOADED=1', 'bash', base.wsl(build)], 120)
    firmware_report()


def firmware_report():
    out = OUT / 'firmware_r2'
    row = read(out / 'build.json')
    if row['exit_code'] != 0:
        raise RuntimeError('firmware build failed')
    source = PROJECT.parent / 'software/npu_service.c'
    target, build = out / 'npu_service.c', out / 'build.sh'
    write(EVIDENCE / 'FIRMWARE_BUILD.json', {'status': 'PASS_ISOLATED_FREERTOS_BUILD_ONLY_NOT_EXECUTED', 'step': row,
        'production_service_sha256': sha(source), 'candidate_service_sha256': sha(target), 'build_script_sha256': sha(build),
        'adaptation': 'new endpoint ID50313701 and actual256 MAC/cycle peak, no numeric Golden changed',
        'artifacts': {str(p): {'sha256': sha(p), 'bytes': p.stat().st_size} for p in (out / 'image').iterdir() if p.suffix in ['.elf', '.bin', '.json', '.memh'] and p.is_file()}})


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['bridge-modelsim', 'bridge-verilator', 'native', 'native-compile', 'native-execute', 'control-modelsim', 'control-verilator', 'module-synth', 'firmware', 'firmware-extract'])
    parser.add_argument('--attempt', type=int, default=1)
    args = parser.parse_args()
    if args.stage.startswith('bridge-'):
        bridge(args.stage.split('-')[1], args.attempt)
    elif args.stage.startswith('control-'):
        control(args.stage.split('-')[1], args.attempt)
    elif args.stage == 'firmware-extract':
        firmware_report()
    elif args.stage == 'firmware':
        firmware()
    elif args.stage == 'module-synth':
        module_synth()
    elif args.stage == 'native-execute':
        native_execute(args.attempt)
    else:
        native(args.attempt, args.stage == 'native-compile')
