"""Immutable candidate snapshots, common fixtures, two-tool checks and real PDS."""
import argparse
from collections import Counter
from datetime import datetime
import importlib.util
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
spec = importlib.util.spec_from_file_location('rowtile_r1', HERE.parent / 'vision_rowtile/run.py')
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
read, write, sha, step = base.read, base.write, base.sha, base.step
OUT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_rowtile_pareto')
EVIDENCE = REPO / 'evidence/C10_ROWTILE_PARETO_20261030'
FIXTURES = OUT / 'fixtures'
VARIANTS = {
    'port_m16': (16, 0, 1),
    'agu_m16': (16, 1, 0),
    'agu_port_m16': (16, 1, 1),
    'agu_port_m8': (8, 1, 1),
}


def now():
    return datetime.now().astimezone().isoformat()


def prepare():
    OUT.mkdir(exist_ok=True)
    EVIDENCE.mkdir(exist_ok=True)
    if (OUT / 'FIXTURES.json').exists():
        raise RuntimeError('immutable fixture preparation already exists')
    original = base.OUT / 'fixtures_r2'
    manifest = read(base.OUT / 'FIXTURES_r2.json')
    for p, v in manifest['fixture_sha256'].items():
        if sha(Path(p)) != v:
            raise RuntimeError('frozen fixture changed: ' + p)
    shutil.copytree(original, FIXTURES)
    cases = [[int(v, 16) for v in row.split()]
             for row in (original / 'cases.hex').read_text().splitlines()]
    for case_id, column, value, fixture in [
        (104, 15, 0xffff0000, 1), (105, 12, 0x8000, 1),
        (106, 16, 0xfffff000, 2), (107, 17, 0xffffffc0, 1),
        (108, 18, 0xfffffff0, 1)]:
        c = cases[fixture][:]
        c[0], c[19], c[column] = case_id, 3, value
        cases.append(c)
    # A true source carry across bit28 and a high-bit destination carry.
    # Relocate the data, never alter any expected arithmetic value.
    c = cases[5][:]
    original_bases = [c[i] for i in [15, 16, 17, 18]]
    relocated = [0x8fffff00, 0xf0000000, 0xefffffc0, 0x9fffff00]
    words = []
    for row in (original / 'data_5.hex').read_text().splitlines():
        a, v = row.split()
        address = int(a, 16)
        for old, new, length in zip(original_bases, relocated, [1024, 256, 64, 1024]):
            if old <= address < old + length:
                address += new - old
                break
        words.append('%08x %s\n' % (address, v))
    (FIXTURES / 'data_7.hex').write_text(''.join(words))
    shutil.copy2(original / 'expect_5.hex', FIXTURES / 'expect_7.hex')
    c[0], c[1] = 109, 7
    for i, value in zip([15, 16, 17, 18], relocated):
        c[i] = value
    cases.append(c)
    c = cases[5][:]
    c[0], c[16] = 110, 0xfffff000
    c[1] = 8
    high_weight = []
    for row in (original / 'data_5.hex').read_text().splitlines():
        a, value = row.split()
        address = int(a, 16)
        if 0x04000000 <= address < 0x04000100:
            address += 0xfffff000 - 0x04000000
        high_weight.append('%08x %s\n' % (address, value))
    (FIXTURES / 'data_8.hex').write_text(''.join(high_weight))
    shutil.copy2(original / 'expect_5.hex', FIXTURES / 'expect_8.hex')
    cases.append(c)
    for case_id, fault in [(111, 4), (112, 5)]:
        c = cases[1][:]
        c[0], c[19] = case_id, fault
        cases.append(c)
    if len(cases) != 20:
        raise RuntimeError('test construction count mismatch')
    (FIXTURES / 'cases.hex').write_text('\n'.join(' '.join('%x' % v for v in row)
                                                for row in cases) + '\n')
    result = {'status': 'FROZEN_ORACLE_REUSED_WITH_ADDRESS_AND_FAULT_EXTENSIONS',
              'created_at': now(), 'base_manifest': str(base.OUT / 'FIXTURES_r2.json'),
              'base_manifest_sha256': sha(base.OUT / 'FIXTURES_r2.json'),
              'fixtures': manifest['fixtures'], 'cases': cases,
              'fixture_sha256': {str(p): sha(p) for p in FIXTURES.iterdir() if p.is_file()},
              'new_tests': '5 address rejection, 2 relocated true arithmetic/DDR, earlyRLAST and missingBRESP watchdog',
              'scope': 'MODULE_LAYER_BOUNDARY_NOT_FULL74_CPU_OR_BOARD'}
    write(OUT / 'FIXTURES.json', result)
    write(EVIDENCE / 'FIXTURES.json', result)
    print({'fixtures': len(cases), 'path': str(FIXTURES)})


def configure(name):
    root = OUT / name
    evidence = EVIDENCE / name
    root.mkdir(exist_ok=True)
    evidence.mkdir(exist_ok=True)
    snapshot = root / 'source'
    if not snapshot.exists():
        snapshot.mkdir()
        for p in [HERE / 'vision_rowtile.sv', HERE / 'compare.cpp', HERE / 'tb_vision_rowtile.sv']:
            shutil.copy2(p, snapshot / p.name)
        p = snapshot / 'vision_rowtile.sv'
        lanes, agu, port = VARIANTS[name]
        p.write_text(p.read_text().replace('LANES=16, RECURSIVE_AGU=0, SINGLE_OUTPUT=0',
              'LANES=%d, RECURSIVE_AGU=%d, SINGLE_OUTPUT=%d' % (lanes, agu, port)))
        write(root / 'SNAPSHOT.json', {
            'created_at': now(), 'name': name, 'parameters': dict(zip(['LANES', 'RECURSIVE_AGU', 'SINGLE_OUTPUT'], VARIANTS[name])),
            'source_base_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO, text=True).strip(),
            'sha256': {str(p): sha(p) for p in snapshot.iterdir()},
            'generator_sha256': {str(p): sha(p) for p in [HERE / 'run.py', HERE / 'vision_rowtile.sv']},
            'device': 'PG2L200H -6 FBB676', 'clock_mhz': 50,
            'module_top': 'vision_rowtile', 'synthesis_budget_seconds': 600,
            'full74_soc_place_route': 'NOT_RUN_REQUIRES_GRAPH_ADAPTER'})
    for p, v in read(root / 'SNAPSHOT.json')['sha256'].items():
        if sha(Path(p)) != v:
            raise RuntimeError('immutable source snapshot changed: ' + p)
    base.HERE = snapshot
    base.OUT = root
    base.EVIDENCE = evidence
    base.SOURCE = snapshot / 'vision_rowtile.sv'
    base.SOURCES = [base.SOURCE] + base.SOURCES[1:]
    base.FIXTURE_DIR = FIXTURES
    base.FIXTURE_RECORD = OUT / 'FIXTURES.json'
    return root, evidence


def verify(name, engine):
    root, evidence = configure(name)
    # Existing driver supplies the vendor-APM ModelSim test, C++ Verilator
    # test, explicit fatal/timeout gate and immutable fixture identity check.
    if engine == 'verilator':
        # Keep each candidate's generated object graph independent.
        attempt = 300 + list(VARIANTS).index(name)
    else:
        attempt = 1
    try:
        base.simulate(engine, attempt)
    except Exception as exc:
        write(evidence / ('FAIL_' + engine.upper() + '.json'),
              {'status': 'FAIL', 'created_at': now(), 'error': str(exc), 'directory': str(root)})
        raise


def parse_mapping(vm):
    text = vm.read_text()
    modules = dict(re.findall(r'^module\s+(\S+)(.*?^endmodule)', text, re.M | re.S))
    top = modules['vision_rowtile']
    ram = []
    for match in re.finditer(r'(GTP_DRM\w+)\s*/\*\s*(.*?)\s*\*/\s*#\((.*?)\)\s+(\\\S+|\w+)\s*\((.*?)\);', top, re.S):
        kind, original, parameters, name, body = match.groups()
        params = dict(re.findall(r'\.(\w+)\s*\(([^)]+)\)', parameters))
        ports = dict(re.findall(r'\.(\w+)\s*\((.*?)\)(?:,|\s*$)', body, re.M | re.S))
        group = 'input_ring' if 'line_bank' in name else 'weight' if 'b_mem' in name else 'output_pack' if 'out_mem' in name else 'other'
        ram.append({'primitive': kind, 'instance': name, 'group': group,
                    'parameters': {k: v.strip() for k, v in params.items() if not k.startswith('INIT')},
                    'ports': {k: v.strip() for k, v in ports.items() if k in ['CLKA', 'CLKB', 'CEA', 'CEB', 'WEA', 'WEB', 'ADDRA', 'ADDRB', 'CSA', 'CSB', 'DIA', 'DIB']}})
    return {'instances': ram, 'totals': {g: {
        'instances': sum(v['group'] == g for v in ram),
        'drm': sum(.5 if '18K' in v['primitive'] else 1 for v in ram if v['group'] == g)}
        for g in sorted(set(v['group'] for v in ram))},
        'top_arithmetic_apm': re.findall(r'GTP_APM\w+\s*/\*\s*(.*?)\s*\*/', top)}


def normalized(record):
    return [re.search(r'ROWTILE_(?:CASE_PASS|NEGATIVE_PASS|DIRECTED_PASS|READ_BURST|WRITE_BURST) .*', v).group(0)
            for v in record['markers'] if re.search(r'ROWTILE_(?:CASE_PASS|NEGATIVE_PASS|DIRECTED_PASS|READ_BURST|WRITE_BURST) .*', v)]


def timing_summary(report):
    result = {'scope': 'INTERNAL_MODULE_SYNTHESIS_ESTIMATE_NOT_ROUTED_STA'}
    frequency = re.search(r'npu_clk_50\s+50\.0000 MHz\s+([\d.]+) MHz', report)
    if frequency:
        result['estimated_fmax_mhz'] = float(frequency.group(1))
    for key, title in [('slow_setup', 'Setup Summary(Slow Corner):'), ('slow_hold', 'Hold Summary(Slow Corner):')]:
        section = report.split(title, 1)[1].split('====================================================================================================', 1)[0]
        row = re.search(r'npu_clk_50\s+npu_clk_50\s+([\d.-]+)\s+([\d.-]+)', section)
        if row:
            result[key + '_wns_tns_ns'] = list(map(float, row.groups()))
    return result


def synth(name):
    root, evidence = configure(name)
    locked = base.identity()
    sim = [read(root / (v + '.json')) for v in ['MODELSIM', 'VERILATOR']]
    if any(v['input_sha256'] != locked or not v['status'].startswith('PASS_') for v in sim):
        raise RuntimeError('same-source two-tool qualification required')
    markers = normalized(sim[0])
    if markers != normalized(sim[1]) or len([v for v in markers if v.startswith(('ROWTILE_CASE_PASS ', 'ROWTILE_NEGATIVE_PASS '))]) != 20:
        raise RuntimeError('cross-tool exact result/count mismatch')
    out = root / 'module_synth'
    out.mkdir(exist_ok=False)
    fdc = out / 'npu50.fdc'
    fdc.write_text('create_clock -name npu_clk_50 -period 20 [get_ports clock]\n')
    shutil.copy2(base.RTL / 'silu.mem', out / 'silu.mem')
    candidate = out / 'vision_rowtile.sv'
    candidate.write_text(base.SOURCE.read_text().replace('parameter LUT_FILE="silu.mem"',
        'parameter LUT_FILE="' + (out / 'silu.mem').as_posix() + '"'))
    inputs = [candidate] + base.SOURCES[1:]
    tcl = out / 'run.tcl'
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
    run = step(out, 'pds', [base.PDS, '-file', tcl], 600)
    log = (out / 'pds.log').read_text(errors='replace')
    resources = {}
    for key, pattern in [('lut', r'Total LUTs:\s+([\d.]+)'), ('lutram', r'LUTs as dram:\s+([\d.]+)'),
                         ('ff', r'Total Registers:\s+([\d.]+)'), ('drm', r'Total DRMs =\s+([\d.]+)'),
                         ('apm', r'Total APMs =\s+([\d.]+)')]:
        values = re.findall(pattern, log)
        if values:
            resources[key] = float(values[-1])
    complete = len(resources) == 5 and 'Process "Synthesize" done.' in log and not re.search(
        'Memory alloc failed|Cannot open specified data file|Program Error Out', log)
    vm = out / 'prj_tasks/syn_1/synthesize/vision_rowtile_syn.vm'
    mapping = base.mapped_counts(vm, 'vision_rowtile') if complete else None
    detail = parse_mapping(vm) if complete else None
    if complete and (mapping['apm'] != resources['apm'] or mapping['drm'] != resources['drm'] or
                     sum(v['drm'] for v in detail['totals'].values()) != resources['drm']):
        raise RuntimeError('actual mapped primitive totals disagree')
    snr = vm.parent / 'vision_rowtile.snr'
    report = snr.read_text() if complete else ''
    paths = re.findall(r'Startpoint\s*:\s*([^\n]+)\nEndpoint\s*:\s*([^\n]+)', report)
    result = {'status': 'PASS_MODULE_PDS_MAPPING_NOT_SOC_STA' if complete else 'FAIL_MODULE_SYNTHESIS',
              'name': name, 'created_at': now(), 'run': run, 'resources': resources,
              'mapped': mapping, 'ram_totals': detail['totals'] if detail else None,
              'top_arithmetic_apm': len(detail['top_arithmetic_apm']) if detail else None,
              'critical_path_endpoints_first10': paths[:10], 'source_sha256': locked,
              'timing': timing_summary(report) if complete else None,
              'snapshot': read(root / 'SNAPSHOT.json'), 'cross_tool_exact_equality': True,
              'markers': markers, 'artifact_sha256': {str(p): sha(p) for p in inputs +
                   [fdc, tcl, out / 'silu.mem', out / 'tile.pds', vm, snr, vm.with_suffix('.adf')] if p.exists()},
              'qualification': 'MODULE_LOGICAL128_TRANSPORT_DDR_BFM_ONLY',
              'full74_soc_place_route_sta_board': 'NOT_RUN_REQUIRES_GRAPH_AND_SHARED_AXI_INTEGRATION'}
    if detail:
        write(evidence / 'RAM_MAPPING.json', {'netlist': str(vm), 'sha256': sha(vm), **detail})
        lines = report.splitlines()
        (evidence / 'TIMING_EXCERPT.snr').write_text('Full protected report: ' + str(snr) +
            '\nSHA256: ' + sha(snr) + '\n' + '\n'.join(lines[:110] + lines[350:650]) + '\n')
    for p in [tcl, fdc, root / 'SNAPSHOT.json']:
        shutil.copy2(p, evidence / p.name)
    write(root / 'SYNTHESIS.json', result)
    write(evidence / 'SYNTHESIS.json', result)
    print({k: result[k] for k in ['name', 'status', 'resources', 'ram_totals', 'top_arithmetic_apm']})


def compare():
    rows = []
    old = read(REPO / 'evidence/C10_VISION_ROWTILE_20261030/RESULT.json')
    rows.append({'candidate': 'frozen_r1', 'resources': old['resources'], 'top_apm': 35,
                 'directed_cases': 11, 'qualification': 'MODULE_ONLY_PREVIOUS_RUN',
                 'decision': 'REFERENCE_OLD_150_CAP_SUPERSEDED_NOT_RERUN'})
    for name in VARIANTS:
        p = OUT / name / 'SYNTHESIS.json'
        if not p.exists():
            rows.append({'candidate': name, 'decision': 'INCOMPLETE'})
            continue
        r = read(p)
        cases = []
        for marker in r['markers']:
            if marker.startswith('ROWTILE_CASE_PASS '):
                v = dict(re.findall(r'(\w+)=([0-9a-f]+)', marker))
                v = {k: int(x, 16 if k == 'CRC' else 10) for k, x in v.items()}
                v['mac_utilization_wall'] = v['products'] / (VARIANTS[name][0] * 16 * v['cycles'])
                v['payload_bytes_per_mac'] = (v['read_bytes'] + v['write_bytes']) / v['products']
                cases.append(v)
        rows.append({'candidate': name, 'resources': r['resources'], 'top_apm': r['top_arithmetic_apm'],
                     'ram': r['ram_totals'], 'directed_cases': 20, 'cases': cases,
                     'qualification': r['qualification'], 'decision': 'PARETO_REVIEW_PENDING',
                     'synthesis_seconds': r['run']['seconds'], 'evidence': str(EVIDENCE / name / 'SYNTHESIS.json')})
        snr = OUT / name / 'module_synth/prj_tasks/syn_1/synthesize/vision_rowtile.snr'
        rows[-1]['timing'] = timing_summary(snr.read_text())
    axes = ['lut', 'ff', 'drm', 'apm', 'lutram']
    for row in rows[1:]:
        if 'resources' not in row:
            continue
        row['module_resource_dominated_by'] = [other['candidate'] for other in rows[1:]
            if other is not row and 'resources' in other and
            all(other['resources'][k] <= row['resources'][k] for k in axes) and
            any(other['resources'][k] < row['resources'][k] for k in axes)]
    model = read(REPO / 'evidence/C10_VISION_ROWTILE_20261030/MODEL_CORRECTED.json')['rows'][0]
    graph = read(base.DATA / 'connected_graph.json')['ops']
    for row in rows[1:]:
        if 'resources' not in row:
            continue
        lanes = VARIANTS[row['candidate']][0]
        forecast = sum(o['h'] * ((o['w'] + lanes - 1) // lanes) * ((o['cout'] + 15) // 16) *
                       (o['cin'] * o['k'] ** 2 + lanes + 6) for o in graph if o['kind'] == 1)
        row['frame_prediction_not_full_graph_measurement'] = {
            'compute_retire_cycles': forecast, 'payload_bytes': model['predicted_payload_bytes'],
            'input_commands': model['input_commands'], 'mac_ideal_lower_bound_seconds': 4371456000 / (lanes * 16 * 50e6),
            'serial_seconds_with_300_to_600MBps_and_half_us_input_command':
                [forecast / 50e6 + model['predicted_payload_bytes'] / bw + model['input_commands'] * .5e-6
                 for bw in [600e6, 300e6]],
            'limitation': 'DDR/controller/video contention, remaining commands, nonconv/post control and graph adapter are not measured.'}
        row['decision'] = {'port_m16': 'REJECT_ALONE_COMBINATION_SAVES19APM_FOR115FF',
                           'agu_m16': 'REJECT_DOMINATED_BY_COMBINATION',
                           'agu_port_m16': 'KEEP_FOR_GRAPH_ADAPTER_NOT_SOC_OR_PLACE_YET',
                           'agu_port_m8': 'KEEP_AREA_FALLBACK_NO_SECOND_GRAPH_RUN_NOW'}[row['candidate']]
    result = {'created_at': now(), 'status': 'ACTUAL_MODULE_PARETO_NOT_SOC_PROJECTION',
              'baseline_soc': {'lut': 102318, 'ff': 100719, 'drm': 392.5, 'apm': 569, 'lutram': 9521,
                               'place_worst_percent': 297.4, 'route': 'NO_PASS'},
              'rows': rows, 'same_model': 'REFERENCE640_COCO_NOT_FACE',
              'note': 'M8 and M16 are different throughput points. Resource dominance alone is not delivery or timing dominance.'}
    write(EVIDENCE / 'COMPARISON.json', result)
    print(json.dumps([{k: v for k, v in row.items() if k not in ['cases', 'ram']} for row in rows], indent=2))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['prepare', 'verify', 'synth', 'compare'])
    parser.add_argument('--candidate', choices=list(VARIANTS))
    parser.add_argument('--engine', choices=['modelsim', 'verilator'])
    args = parser.parse_args()
    if args.stage == 'prepare':
        prepare()
    elif args.stage == 'verify':
        verify(args.candidate, args.engine)
    elif args.stage == 'synth':
        synth(args.candidate)
    else:
        compare()
