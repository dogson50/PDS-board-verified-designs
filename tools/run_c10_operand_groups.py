"""Single isolated B-operand row-group prototype, retaining all MACs and cycles."""
import argparse
from collections import Counter
import difflib
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from modelsim_result_gate import result_gate
from run_c10_boot_placement import PDS, REPO, TOP, read, sha, write

ROOT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/operand_groups_r1')
BASE = ROOT.parent / 'capture_fanout_r1/soc_synth_initialized/P125AdaptiveCompute.sv'
RTL = REPO / 'third_party/p125-npu/rtl/p125_npu_c10_20261028'
EVIDENCE = REPO / 'evidence/C10_OPERAND_GROUPS_20261029'


def operand_mapping(vm):
    from analyze_c10_interconnect import modules, cells
    module = modules(vm, ['P125AdaptiveCompute'])['P125AdaptiveCompute']
    flops = [c for c in cells(module) if c['kind'].startswith('GTP_DFF')
             and re.match(r'localB_\d', c['instance'])]
    pairs = re.findall(r'\bbbl_mac2_s8_exact\w*\s+(pair(?:_\d+)?)\s*\((.*?)\);', module, re.S)
    targets = {}
    for name, body in pairs:
        pins = dict(re.findall(r'\.(b[01])\s*\(([^()]*)\)', body))
        for pin, net in pins.items():
            targets[(name, pin)] = net.strip()
    expected = {(row['pair'], row['pin']): row['target'] for row in read(ROOT / 'CANDIDATE.json')['bindings']}
    loads = Counter(targets.values())
    mismatches = [(pair, pin, net, targets.get((pair, pin)))
                  for (pair, pin), net in expected.items() if targets.get((pair, pin)) != net]
    return {'scope': 'ACTUAL_MAPPED_MAC_PAIR_BYTE_PORTS_NOT_ROUTED_APM_PIN_FANOUT',
            'netlist_sha256': sha(vm), 'all_b_ff': len(flops),
            'new_group_ff': sum('_rg' in c['instance'] for c in flops),
            'mapped_pair_count': len(pairs), 'mapped_b_ports': len(targets),
            'distinct_byte_drivers': len(loads), 'max_pair_byte_load': max(loads.values(), default=0),
            'load_histogram': dict(Counter(loads.values())), 'mismatches': mismatches,
            'pass': (len(pairs) == 512 and len(targets) == 1024 and not mismatches
                     and len(loads) == 256 and set(loads.values()) == {4}
                     and len(flops) == 2048)}


def prepare():
    if sha(BASE) != '356cb5a2d27123e9c17b4c12be53ab80f30015f31383d393ed5d55337559f5f7':
        raise RuntimeError('qualified compute source changed')
    ROOT.mkdir(exist_ok=False)
    EVIDENCE.mkdir(exist_ok=True)
    text = BASE.read_text(encoding='utf-8')
    (ROOT / 'baseline.sv').write_text(text.replace('module P125AdaptiveCompute(', 'module P125AdaptiveComputeRef('))
    declarations = re.findall(r'^  reg  \[7:0\]   (localB_\d+(?:_\d+)?);$', text, re.M)
    if len(declarations) != 64:
        raise RuntimeError('expected64 original B bytes')
    assignments = dict(re.findall(r'^      (localB_\d+(?:_\d+)?) <= (.*);$', text, re.M))
    if set(assignments) != set(declarations):
        raise RuntimeError('operand assignment coverage changed')
    for name in declarations:
        anchor = '  reg  [7:0]   ' + name + ';'
        extra = '\n'.join('  (* syn_preserve=1, syn_keep=1 *) reg [7:0] ' + name + '_rg%d;' % group
                          for group in range(1, 4))
        text = text.replace(anchor, '  (* syn_preserve=1, syn_keep=1 *) reg [7:0] ' + name + ';\n' + extra)
        anchor = '      ' + name + ' <= ' + assignments[name] + ';'
        text = text.replace(anchor, anchor + '\n' + '\n'.join(
            '      ' + name + '_rg%d <= ' % group + assignments[name] + ';' for group in range(1, 4)))
    bindings = []
    def bind(match):
        prefix, name, body = match.groups()
        number = 0 if name == 'pair' else int(name.split('_')[1])
        row = (number % 128) // 8
        group = row // 4
        for pin in ['b0', 'b1']:
            original = re.search(r'\.' + pin + r'\s*\((localB_\d+(?:_\d+)?)\)', body).group(1)
            target = original + ('_rg%d' % group if group else '')
            body = re.sub(r'(\.' + pin + r'\s*\()' + original + r'(\))',
                          lambda m: m.group(1) + target + m.group(2), body)
            bindings.append({'pair': name, 'pin': pin, 'original': original, 'target': target,
                             'mesh': number // 128, 'row': row, 'group': group})
        return prefix + name + ' (' + body + ');'
    text, count = re.subn(r'(bbl_mac2_s8_exact\s*#\(.*?\)\s+)(pair(?:_\d+)?)\s*\((.*?)\);', bind, text, flags=re.S)
    if count != 512 or len(bindings) != 1024:
        raise RuntimeError('MAC binding coverage changed')
    (ROOT / 'P125AdaptiveCompute.sv').write_text(text)
    # Removing only the new copies/attributes and reverting their port aliases
    # must reproduce the qualified source exactly.
    reverse = re.sub(r'^  \(\* syn_preserve=1, syn_keep=1 \*\) reg \[7:0\] localB_\d+(?:_\d+)?_rg[123];\n', '', text, flags=re.M)
    reverse = re.sub(r'^      localB_\d+(?:_\d+)?_rg[123] <= .*;\n', '', reverse, flags=re.M)
    reverse = re.sub(r'  \(\* syn_preserve=1, syn_keep=1 \*\) reg \[7:0\] (localB_\d+(?:_\d+)?);', r'  reg  [7:0]   \1;', reverse)
    reverse = re.sub(r'(localB_\d+(?:_\d+)?)_rg[123](?=\))', r'\1', reverse)
    if reverse != BASE.read_text(encoding='utf-8'):
        raise RuntimeError('unaccounted executable RTL difference')
    assertions = []
    for name in declarations:
        for group in range(1, 4):
            assertions.append('    if (dut.%s_rg%d !== dut.%s) $fatal(1,"operand group mismatch");' % (name,group,name))
    tb = (REPO / 'tests/tb_c10_operand_groups.sv').read_text()
    tb = tb.replace('// GENERATED_OPERAND_ASSERTIONS', '\n'.join(assertions))
    (ROOT / 'tb_operand_groups.sv').write_text(tb)
    record = {
        'status': 'PREPARED_NOT_VERIFIED', 'single_change': 'Four same-edge B operand copies per16row mesh; each copy drives4rows.',
        'hypothesis': 'Reduce long B-register-to-APM broadcast edges without changing MAC schedule or DDR traffic.',
        'baseline_sha256': sha(BASE), 'candidate_sha256': sha(ROOT / 'P125AdaptiveCompute.sv'),
        'source': str(BASE), 'reverse_transform_exact': True, 'bindings': bindings,
        'expected_deltas': {'ff': 1536, 'drm': 0, 'apm': 0, 'ddr_bytes': 0, 'cycles': 0,
                            'additional_mux_stages': 0, 'b_operand_loads_per_copy': [16,4]},
        'risk': 'Replicated sampling inputs/clock enables may move congestion upstream; no physical improvement claimed before a same-seed wholeSoC Place.',
        'stop_rule': 'Reject any cycle/data/reset/backpressure mismatch, merged-away groups, >5percent module LUT growth, or increased DRM/APM. Module synth10min; directed test60s.',
    }
    write(ROOT / 'CANDIDATE.json', record)
    write(EVIDENCE / 'CANDIDATE.json', record)
    print('PREPARED_ONE_B_OPERAND_GROUP_CANDIDATE', flush=True)


def simulate():
    model = Path('A:/modletech64_2020.4/win64')
    out = ROOT / 'directed'
    out.mkdir(exist_ok=False)
    ini = out / 'modelsim.ini'
    ini.write_text('[Library]\nwork = ' + (out / 'work').as_posix() + '\n')
    commands = [
        ('vlib', [model / 'vlib.exe', 'work']),
        ('compile', [model / 'vlog.exe', '-sv', '-modelsimini', ini, '+define+VERILATOR',
                     ROOT / 'baseline.sv', ROOT / 'P125AdaptiveCompute.sv',
                     RTL / 'bbl_mac2_s8_exact.sv', RTL / 'bbl_mac2_s8_apm.sv', ROOT / 'tb_operand_groups.sv']),
        ('simulate', [model / 'vsim.exe', '-batch', '-modelsimini', ini, '-onfinish', 'stop',
                      'work.tb_c10_operand_groups', '-do', result_gate('OPERAND_GROUPS_PASS', out / 'qualification.done')]),
    ]
    rows = []
    for name, command in commands:
        started = time.monotonic()
        log = out / (name + '.log')
        with log.open('wb') as stream:
            code = subprocess.run([str(p) for p in command], cwd=out, stdout=stream,
                                  stderr=subprocess.STDOUT, timeout=60).returncode
        row = {'stage': name, 'exit_code': code, 'seconds': round(time.monotonic()-started,3),
               'command': [str(p) for p in command], 'log_sha256': sha(log)}
        rows.append(row)
        write(out / 'RESULT.json', {'status': 'RUNNING_OR_FAIL', 'stages': rows})
        print(json.dumps(row), flush=True)
        if code:
            raise RuntimeError(log.read_text(errors='replace')[-2000:])
    record = {'status': 'PASS_CYCLE_EXACT_B_OPERAND_AND_COMPUTE_DIRECTED_NOT_FULL74', 'stages': rows,
              'candidate_sha256': sha(ROOT / 'P125AdaptiveCompute.sv'), 'tb_sha256': sha(ROOT / 'tb_operand_groups.sv'),
              'mac_model': 'PRODUCTION_SIGNED_BEHAVIORAL_APM_PATH_NOT_VENDOR_PRIMITIVE',
              'scope': 'all3modes,K1to2304,output stalls,overlap,reset; formal frozen graph74 prohibits accumulate/defer; no new Full74 qualification'}
    write(out / 'RESULT.json', record)
    write(EVIDENCE / 'DIRECTED.json', record)
    shutil.copy2(out / 'simulate.log', EVIDENCE / 'directed.log')


def synth():
    directed = json.loads((ROOT / 'directed/RESULT.json').read_text())
    if not directed['status'].startswith('PASS_'):
        raise RuntimeError('directed gate incomplete')
    out = ROOT / 'module_synth'
    out.mkdir(exist_ok=False)
    fdc = out / 'compute.fdc'
    fdc.write_text('create_clock -name npu_clk_50 -period 20 [get_ports clock]\n')
    designs = '\n'.join('add_design {' + p.as_posix() + '} -library work' for p in [
        ROOT / 'P125AdaptiveCompute.sv', RTL / 'bbl_mac2_s8_exact.sv', RTL / 'bbl_mac2_s8_apm.sv'])
    script = out / 'run.tcl'
    script.write_text('''create_project {%s} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
%s
add_constraint {%s}
set_option -options {top_module P125AdaptiveCompute top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 10
save_project
exit
''' % ((out / 'compute.pds').as_posix(), designs, fdc.as_posix()))
    started = time.monotonic()
    with (out / 'pds.log').open('wb') as stream:
        code = subprocess.run([str(PDS), '-file', str(script)], cwd=out,
                              stdout=stream, stderr=subprocess.STDOUT, timeout=660).returncode
    text = (out / 'pds.log').read_text(errors='replace')
    resources = {}
    for key, pattern in [('lut', r'Total LUTs:\s+(\d+)'), ('lutram', r'LUTs as dram:\s+(\d+)'),
                         ('ff', r'Total Registers:\s+(\d+)'), ('drm', r'Total DRMs =\s+([\d.]+)'),
                         ('apm', r'Total APMs =\s+([\d.]+)')]:
        values = re.findall(pattern, text)
        if values:
            resources[key] = float(values[-1])
    record = {'status': 'PASS_SYNTHESIS_ONLY' if code == 0 and len(resources) == 5 else 'FAIL_SYNTHESIS',
              'resources': resources, 'seconds': round(time.monotonic()-started,3),
              'candidate_sha256': sha(ROOT / 'P125AdaptiveCompute.sv'),
              'log_sha256': sha(out / 'pds.log'), 'exit_code': code,
              'scope': 'MODULE_MAPPING_ONLY_NOT_WHOLE_SOC_PHYSICAL_GAIN'}
    from analyze_c10_interconnect import modules, cells
    vm = out / 'prj_tasks/syn_1/synthesize/P125AdaptiveCompute_syn.vm'
    if vm.exists():
        module = modules(vm, ['P125AdaptiveCompute'])['P125AdaptiveCompute']
        primitive_cells = cells(module)
        b_flops = [c for c in primitive_cells if c['kind'].startswith('GTP_DFF')
                   and re.match(r'localB_\d', c['instance'])]
        groups = [c for c in b_flops if '_rg' in c['instance']]
        record['mapped_operand_ff'] = {'all_b':len(b_flops), 'new_row_group_copies':len(groups)}
        record['mapped_vm'] = {'path':str(vm),'sha256':sha(vm)}
        baseline = json.loads((ROOT.parent / 'capture_fanout_r1/positive_synth/RESULT.json').read_text())
        record['baseline_resources'] = baseline['resources']
        record['deltas'] = {key:resources[key]-baseline['resources'][key] for key in resources}
        record['mapping_gate'] = (len(groups)>=1536 and resources.get('drm')==0 and resources.get('apm')==515
                                  and resources.get('lut',1e9)<=baseline['resources']['lut']*1.05)
        if not record['mapping_gate']:
            record['decision']='REJECT_OR_DIAGNOSE_MAPPING_NOT_WHOLE_SOC_GAIN'
        else:
            record['decision']='ELIGIBLE_FOR_FULL74_NOT_YET_SOC_OR_PHYSICAL_PASS'
    write(out / 'RESULT.json', record)
    write(EVIDENCE / 'MODULE_SYNTHESIS.json', record)
    print(json.dumps(record), flush=True)


def archive_full74():
    full = read(ROOT / 'full74/RESULT.json')
    baseline_log = (ROOT.parent / 'boot_read_ports_r1/full74/run.log').read_text(errors='replace')
    log = (ROOT / 'full74/run.log').read_text(errors='replace')
    trace = re.findall(r'^CPU74_OP_PASS .+$', log, re.M)
    baseline_trace = re.findall(r'^CPU74_OP_PASS .+$', baseline_log, re.M)
    final = re.search(r'^PASS P125_CPU74 .+$', log, re.M)
    baseline_final = re.search(r'^PASS P125_CPU74 .+$', baseline_log, re.M)
    passed = (full['status'] == 'PASS' and full['sha256'] == sha(ROOT / 'P125AdaptiveCompute.sv')
              and len(trace) == 74 and trace == baseline_trace
              and final is not None and baseline_final is not None
              and final.group() == baseline_final.group())
    comparison = {'status': 'PASS_SAME_FULL74_CYCLES_DDR_RESULTS' if passed else 'FAIL_OR_DIAGNOSE_FULL74_DIFFERENCE',
                  'scope': full['clock_qualification'], 'operation_trace_count': len(trace),
                  'all_operation_markers_equal': trace == baseline_trace,
                  'final_marker_equal': bool(final and baseline_final and final.group() == baseline_final.group()),
                  'final_marker': final.group() if final else None,
                  'candidate_log_sha256': sha(ROOT / 'full74/run.log'),
                  'baseline_log_sha256': sha(ROOT.parent / 'boot_read_ports_r1/full74/run.log'),
                  'candidate_result_sha256': sha(ROOT / 'full74/RESULT.json')}
    for name in ('RESULT.json', 'run.log'):
        shutil.copy2(ROOT / 'full74' / name, EVIDENCE / ('FULL74_' + name))
    write(EVIDENCE / 'FULL74_COMPARISON.json', comparison)
    print(json.dumps(comparison), flush=True)
    return passed


def archive_soc():
    out = ROOT / 'soc_synth_initialized'
    result = read(out / 'RESULT.json')
    if result['status'] != 'PASS_SYNTHESIS_ONLY':
        raise RuntimeError('completed synthesis required')
    report = Path(result['snr']['path'])
    tables, current = {}, None
    for line in report.read_text(errors='replace').splitlines():
        header = re.match(r'^(Setup|Hold|Recovery|Removal) Summary\((Slow|Fast) Corner\):', line)
        if header:
            current = '_'.join(header.groups()).lower()
            tables[current] = []
        elif re.match(r'^\w.* Summary\(', line):
            current = None
        elif current:
            row = re.fullmatch(r'\s*(\S+)\s+(\S+)\s+(-?[\d.]+)\s+(-?[\d.]+)\s+(\d+)\s+(\d+)\s*', line)
            if row:
                launch, capture, worst, total, failing, endpoints = row.groups()
                tables[current].append({'launch': launch, 'capture': capture,
                    'worst_ns': float(worst), 'total_ns': float(total),
                    'failing_endpoints': int(failing), 'total_endpoints': int(endpoints)})
    timing = {'scope': 'SYNTHESIS_ESTIMATE_NOT_PLACED_ROUTED_MULTICORNER_STA',
              'source_report': str(report), 'source_sha256': sha(report), 'tables': tables}
    write(EVIDENCE / 'SOC_TIMING_ESTIMATE.json', timing)
    artifacts = [out / 'RESULT.json', out / 'pds.log', out / 'run.tcl']
    snapshot = ROOT / 'placement_r1/synthesis_project_before_placement.pds'
    if snapshot.exists():
        artifacts.append(snapshot)
    artifacts += [Path(result[key]['path']) for key in ('vm', 'adf', 'snr')]
    artifacts += [Path(row['path']) for row in result['rom_inputs']]
    write(EVIDENCE / 'SOC_ARTIFACT_INDEX.json', {
        'scope': 'EXTERNAL_PROTECTED_SYNTHESIS_ARTIFACTS_NO_LARGE_DATABASES_IN_GIT',
        'source_commit': subprocess.check_output(['git','rev-parse','HEAD'], cwd=REPO, text=True).strip(),
        'artifacts': [{'path': str(p), 'bytes': p.stat().st_size, 'sha256': sha(p)} for p in artifacts],
        'reproduction': 'py -3 tools/run_c10_operand_groups.py --soc-synth (existing output refuses repeat)',
        'constraints_and_inputs': 'SOC_SYNTHESIS.json inputs/rom_inputs SHA list'})
    shutil.copy2(out / 'RESULT.json', EVIDENCE / 'SOC_SYNTHESIS.json')
    print(json.dumps({'resources': result['resources'], 'timing_rows': {k: len(v) for k,v in tables.items()}}))


def soc_synth():
    base = ROOT.parent / 'capture_fanout_r1/soc_synth_initialized'
    baseline = read(base / 'RESULT.json')
    module = read(ROOT / 'module_synth/RESULT.json')
    full = read(ROOT / 'full74/RESULT.json')
    candidate = ROOT / 'P125AdaptiveCompute.sv'
    manifest = read(ROOT / 'CANDIDATE.json')
    if not archive_full74():
        raise RuntimeError('Full74 cycle/data/DDR comparison failed')
    log = (ROOT / 'full74/run.log').read_text(errors='replace')
    final = re.search(r'^PASS P125_CPU74 (.+)$', log, re.M)
    counts = dict(re.findall(r'(\w+)=(\d+)', final.group(1))) if final else {}
    required = {'ops': '74', 'conv': '63', 'detections': '4', 'full74_function': '1',
                'source_oracle_preloaded': '0', 'verified_bytes': '17555200'}
    if (baseline['status'] != 'PASS_SYNTHESIS_ONLY' or baseline['resources']['drm'] != 392.5
            or module['status'] != 'PASS_SYNTHESIS_ONLY' or not module['mapping_gate']
            or full['status'] != 'PASS' or any(counts.get(k) != v for k, v in required.items())
            or full['sha256'] != sha(candidate) or sha(candidate) != manifest['candidate_sha256']
            or sha(BASE) != manifest['baseline_sha256'] or not manifest['reverse_transform_exact']):
        raise RuntimeError('same-source functional/module gate not met')
    boot = ROOT.parent / 'boot_read_ports_r1/soc_boot_sram.v'
    if full['overrides_sha256']['soc_boot_sram.v'] != sha(boot):
        raise RuntimeError('Full74 Boot override differs')
    for row in baseline['inputs'] + baseline['rom_inputs']:
        if sha(Path(row['path'])) != row['sha256']:
            raise RuntimeError('qualified baseline input changed: ' + row['path'])
    out = ROOT / 'soc_synth_initialized'
    out.mkdir(exist_ok=False)
    local = out / candidate.name
    shutil.copy2(candidate, local)
    template = (base / 'run.tcl').read_text(encoding='utf-8-sig')
    template, count = re.subn(r'create_project \{[^}]+\}',
        'create_project {' + (out / 'capacity_soc.pds').as_posix() + '}', template, count=1)
    if count != 1 or template.count(BASE.as_posix()) != 1:
        raise RuntimeError('unexpected synthesis input template')
    template = template.replace(BASE.as_posix(), local.as_posix())
    roms = []
    for row in baseline['rom_inputs']:
        target = out / row['relative_path']
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(row['path'], target)
        if sha(target) != row['sha256']:
            raise RuntimeError('ROM copy mismatch')
        roms.append(dict(row, path=str(target)))
    script = out / 'run.tcl'
    script.write_text(template, encoding='utf-8')
    inputs = [{'kind': kind, 'path': path, 'sha256': sha(Path(path))}
              for kind, path in re.findall(r'(?m)^add_(design|constraint) \{([^}]+)\}', template)]
    record = {'status': 'RUNNING_SYNTHESIS_ONLY', 'variant': 'B_OPERAND_FOUR_ROW_GROUPS',
              'cpu_hz': 125000000, 'npu_hz': 50000000, 'enable_npu': 1,
              'resources_baseline': baseline['resources'], 'boot_image_bound': True,
              'inputs': inputs, 'rom_inputs': roms, 'script_sha256': sha(script),
              'full74_result_sha256': sha(ROOT / 'full74/RESULT.json'),
              'full74_counts': counts, 'module_result_sha256': sha(ROOT / 'module_synth/RESULT.json'),
              'source_result_sha256': sha(base / 'RESULT.json'), 'max_threads': 16,
              'route_allowed': False, 'scope': 'SYNTHESIS_ONLY_NOT_PHYSICAL_GAIN',
              'stop_rule': 'No Place unless actual mapped groups persist, DRM<=395, APM unchanged, and INIT audit passes'}
    write(out / 'RESULT.json', record)
    started = time.monotonic()
    print('START single whole-SoC synthesis; no automatic Place or Route', flush=True)
    with (out / 'pds.log').open('wb') as stream:
        process = subprocess.Popen([str(PDS), '-file', str(script)], cwd=out,
                                   stdout=stream, stderr=subprocess.STDOUT)
        record['pid'] = process.pid
        write(out / 'RESULT.json', record)
        code = process.wait()
    text = (out / 'pds.log').read_text(errors='replace')
    resources = {}
    for key, pattern in [('lut', r'Total LUTs:\s+(\d+)'), ('lutram', r'LUTs as dram:\s+(\d+)'),
                         ('ff', r'Total Registers:\s+(\d+)'), ('drm', r'Total DRMs =\s+([\d.]+)'),
                         ('apm', r'Total APMs =\s+([\d.]+)')]:
        values = re.findall(pattern, text)
        if values:
            resources[key] = float(values[-1])
    errors = re.findall(r'^.*Cannot open specified data file.*$', text, re.M)
    passed = (code == 0 and len(resources) == 5 and not errors
              and not re.search('Memory alloc failed|Program Error Out', text))
    record.update(status='PASS_SYNTHESIS_ONLY' if passed else 'FAIL_OR_INCOMPLETE',
                  resources=resources, seconds=round(time.monotonic()-started, 3), exit_code=code,
                  initialization_errors=errors, pid=None, log_sha256=sha(out / 'pds.log'))
    for extension in ('vm', 'adf', 'snr'):
        stem = TOP if extension == 'snr' else TOP + '_syn'
        path = out / f'prj_tasks/syn_1/synthesize/{stem}.{extension}'
        if path.exists():
            record[extension] = {'path': str(path), 'sha256': sha(path), 'bytes': path.stat().st_size}
    if passed:
        from analyze_c10_interconnect import modules, cells
        from run_c10_capture_fanout import capture_ce_summary
        vm = Path(record['vm']['path'])
        mapped = cells(modules(vm, ['P125AdaptiveCompute'])['P125AdaptiveCompute'])
        groups = [c for c in mapped if c['kind'].startswith('GTP_DFF') and re.match(r'localB_\d', c['instance'])
                  and '_rg' in c['instance']]
        record['new_mapped_b_registers'] = len(groups)
        record['operand_mapping'] = operand_mapping(vm)
        capture = capture_ce_summary(vm)
        record['capture_ce'] = {k: v for k, v in capture.items() if k != 'all_ce_top'}
        record['deltas'] = {k: resources[k]-baseline['resources'][k] for k in resources}
        record['mapping_gate'] = (len(groups) >= 1536 and record['operand_mapping']['pass'] and resources['drm'] <= 395
            and resources['apm'] == baseline['resources']['apm']
            and resources['lut'] <= baseline['resources']['lut']*1.03
            and capture['registers'] == 27648 and capture['max_load'] <= 128)
    write(out / 'RESULT.json', record)
    write(EVIDENCE / 'SOC_SYNTHESIS.json', record)
    print(json.dumps({k: record.get(k) for k in ('status', 'seconds', 'resources', 'deltas', 'mapping_gate')}), flush=True)
    return 0 if passed and record['mapping_gate'] else 1


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--prepare', action='store_true')
    parser.add_argument('--simulate', action='store_true')
    parser.add_argument('--synth', action='store_true')
    parser.add_argument('--soc-synth', action='store_true')
    parser.add_argument('--archive-full74', action='store_true')
    parser.add_argument('--inspect-mapping', action='store_true')
    parser.add_argument('--inspect-soc-mapping', action='store_true')
    parser.add_argument('--archive-soc', action='store_true')
    parser.add_argument('--refresh-testbench', action='store_true')
    parser.add_argument('--archive', action='store_true')
    args = parser.parse_args()
    if subprocess.check_output(['git', 'branch', '--show-current'], cwd=REPO, text=True).strip() != 'feat/d750-soc-p125-c10-integration':
        raise RuntimeError('wrong branch')
    if args.prepare:
        prepare()
    if args.refresh_testbench:
        shutil.move(str(ROOT / 'directed'), str(ROOT / 'directed_rejected_outside_frozen_defer_contract'))
        shutil.copy2(ROOT / 'tb_operand_groups.sv', ROOT / 'tb_initial_illegal_defer.sv')
        text = (REPO / 'tests/tb_c10_operand_groups.sv').read_text()
        declarations = re.findall(r'^  reg  \[7:0\]   (localB_\d+(?:_\d+)?);$', BASE.read_text(), re.M)
        assertions = '\n'.join('    if (dut.%s_rg%d !== dut.%s) $fatal(1,"operand group mismatch");' % (name,group,name)
                               for name in declarations for group in range(1,4))
        (ROOT / 'tb_operand_groups.sv').write_text(text.replace('// GENERATED_OPERAND_ASSERTIONS', assertions))
    if args.simulate:
        simulate()
    if args.synth:
        synth()
    if args.soc_synth:
        raise SystemExit(soc_synth())
    if args.archive_full74:
        raise SystemExit(0 if archive_full74() else 1)
    if args.inspect_mapping:
        mapped = operand_mapping(ROOT / 'module_synth/prj_tasks/syn_1/synthesize/P125AdaptiveCompute_syn.vm')
        write(EVIDENCE / 'MODULE_OPERAND_CONNECTIVITY.json', mapped)
        print(json.dumps(mapped))
        raise SystemExit(0 if mapped['pass'] else 1)
    if args.inspect_soc_mapping:
        result = read(ROOT / 'soc_synth_initialized/RESULT.json')
        if result['status'] != 'PASS_SYNTHESIS_ONLY':
            raise RuntimeError('completed synthesis required')
        mapped = operand_mapping(Path(result['vm']['path']))
        write(EVIDENCE / 'SOC_OPERAND_CONNECTIVITY.json', mapped)
        print(json.dumps(mapped))
        raise SystemExit(0 if mapped['pass'] else 1)
    if args.archive_soc:
        archive_soc()
    if args.archive:
        before=BASE.read_text().splitlines(keepends=True)
        after=(ROOT/'P125AdaptiveCompute.sv').read_text().splitlines(keepends=True)
        (EVIDENCE/'candidate.patch').write_text(''.join(difflib.unified_diff(before,after,
            fromfile='qualified_fanout128/P125AdaptiveCompute.sv',tofile='operand_groups_r1/P125AdaptiveCompute.sv')))
        write(EVIDENCE/'SOURCE_INDEX.json', {
            'directory':str(ROOT), 'source_commit':subprocess.check_output(['git','rev-parse','HEAD'],cwd=REPO,text=True).strip(),
            'inputs':{str(p):sha(p) for p in [BASE,ROOT/'P125AdaptiveCompute.sv',ROOT/'tb_operand_groups.sv',
                                            RTL/'bbl_mac2_s8_exact.sv',RTL/'bbl_mac2_s8_apm.sv']},
            'generator_sha256':sha(Path(__file__)),
            'first_failure':'directed_rejected_outside_frozen_defer_contract/simulate.log',
            'first_failure_reason':'Test requested accumulate/defer prohibited by the unchanged frozen graph74 assertion; test corrected, RTL/Golden not changed.',
            'reproduction':['py -3 tools/run_c10_operand_groups.py --prepare --simulate',
                            'py -3 tools/run_c10_operand_groups.py --synth --archive']})
