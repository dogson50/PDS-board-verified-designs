"""Implement only the qualified IRQ fix; preserve the original native database."""
import argparse
from pathlib import Path
import re
import shutil
import subprocess
import sys

import run as c

sys.path.insert(0, str(c.REPO / 'tools'))
from run_c10_boot_placement import states

OUT = c.OUT / 'implementation_r1'
PROJECT = OUT / 'capacity_soc.pds'


def gate():
    c.verify()
    for mode in range(3):
        row = c.read(c.EVIDENCE / ('CPU_MODE%d.json' % mode))
        if row['status'] != 'PASS_REAL_CPU_SIM_ONLY':
            raise RuntimeError('CPU normal/fault qualification missing')
        for path, digest in row['source_sha256'].items():
            if c.sha(path) != digest:
                raise RuntimeError('CPU-tested source mutated: ' + path)
    directed = c.read(c.EVIDENCE / 'DIRECTED.json')
    if any(directed[k]['status'] != 'PASS_TWO_TOOLS_DIRECTED_ONLY' for k in ['irq', 'events', 'fifo', 'packet']):
        raise RuntimeError('two-tool CDC qualification missing')
    for case in directed.values():
        for path, digest in case['source_sha256'].items():
            if c.sha(path) != digest:
                raise RuntimeError('directed source mutated')
    if c.read(c.OUT / 'resta_r5/timing_cdc.json')['status'] != 'PASS_TOOL_CONSTRAINT_RESTA_NOT_SIGNOFF':
        raise RuntimeError('constraint-only reSTA missing')


def no_other_heavy():
    query = "Get-CimInstance Win32_Process | Where-Object { $_.Name -match '^pds|^vsim' -and $_.ProcessId -ne 63304 } | Select-Object ProcessId,CommandLine | ConvertTo-Json -Compress"
    if subprocess.check_output(['powershell', '-NoProfile', '-Command', query], text=True).strip():
        raise RuntimeError('another heavy EDA task exists')


def persist(row):
    c.write(OUT / 'RESULT.json', row)
    c.write(c.EVIDENCE / 'IMPLEMENTATION.json', row)


def synth():
    gate()
    no_other_heavy()
    OUT.mkdir(exist_ok=False)
    baseline = c.read(c.REPO / 'evidence/C10_VISION_NATIVE_20261030/SOC_SYNTHESIS.json')
    for row in baseline['inputs'] + baseline['rom_inputs']:
        if c.sha(row['path']) != row['sha256']:
            raise RuntimeError('native input changed')
    source = OUT / 'source'
    source.mkdir()
    replacements = {}
    for original in [c.OUT / 'cpu_native_r3/source/vision_soc_endpoint.sv',
                     c.REPO / 'experiments/vision_closure/vision_irq_cdc.sv',
                     c.REPO / 'experiments/vision_closure/vision_irq_events.sv']:
        target = source / original.name
        shutil.copy2(original, target)
        if c.sha(original) != c.sha(target):
            raise RuntimeError('snapshot copy mismatch')
        replacements[original.name] = target
    template = (c.BASE / 'soc_synth_initialized/run.tcl').read_text(encoding='utf-8-sig')
    template, count = re.subn(r'create_project \{[^}]+\}', 'create_project {' + PROJECT.as_posix() + '}', template, count=1)
    if count != 1:
        raise RuntimeError('project anchor')
    old = str(c.BASE / 'native_r3/source/vision_soc_endpoint.sv').replace('\\', '/')
    if template.count(old) != 1:
        raise RuntimeError('endpoint anchor')
    template = template.replace(old, replacements['vision_soc_endpoint.sv'].as_posix())
    at = template.index('add_constraint ')
    template = template[:at] + ''.join('add_design {' + replacements[name].as_posix() + '} -library work\n'
        for name in ['vision_irq_cdc.sv', 'vision_irq_events.sv']) + template[at:]
    roms = []
    for row in baseline['rom_inputs']:
        target = OUT / row['relative_path']
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(row['path'], target)
        roms.append(dict(row, path=str(target)))
    script = OUT / 'synth.tcl'
    script.write_text(template)
    inputs = [{'kind': kind, 'path': path, 'sha256': c.sha(path)} for kind, path in
        re.findall(r'(?m)^add_(design|constraint) \{([^}]+)\}', template)]
    preserved = [row for row in baseline['inputs'] if not row['path'].endswith('/vision_soc_endpoint.sv')]
    if any(row not in inputs for row in preserved):
        raise RuntimeError('unintended non-endpoint change')
    row = {'status': 'RUNNING_SYNTHESIS', 'source_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=c.REPO, text=True).strip(),
        'cpu_hz': 125000000, 'npu_hz': 50000000, 'enable_npu': 1,
        'scope': 'NEW_IRQ_W1C_RTL_IMPLEMENTATION_NOT_OLD_ROUTE_SIGNOFF', 'inputs': inputs, 'rom_inputs': roms,
        'preserved_input_count': len(preserved), 'baseline_resources': baseline['resources'], 'stages': {},
        'qualification_sha256': {name: c.sha(c.EVIDENCE / name) for name in ['CPU_MODE0.json', 'CPU_MODE1.json', 'CPU_MODE2.json', 'DIRECTED.json']}}
    persist(row)
    result = c.step(OUT, 'synthesis', [c.PDS, '-file', script], 1900)
    log = (OUT / 'synthesis.log').read_text(errors='replace')
    valid = result['exit_code'] == 0 and states(PROJECT).get('Synthesize') == 'OK' and not re.search(r'(?m)^E:', log)
    valid = valid and not re.search(r'(?i)(cannot open|failed to open|not found).*\.(mem|memh)', log)
    row.update(status='PASS_SYNTHESIS_PENDING_INIT_AUDIT' if valid else 'FAIL_SYNTHESIS', synthesis=result)
    # Use the same report parser as the frozen SoC, never infer macro capacity.
    sys.path.insert(0, str(c.REPO / 'experiments/vision_native'))
    import importlib.util
    spec = importlib.util.spec_from_file_location('native_resource_reader', c.REPO / 'experiments/vision_native/run.py')
    native = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(native)
    row['resources'] = native.resource_values(log)
    row['deltas'] = {k: v - baseline['resources'][k] for k, v in row['resources'].items()}
    for ext in ['vm', 'adf', 'snr']:
        path = OUT / ('prj_tasks/syn_1/synthesize/' + c.TOP + ('' if ext == 'snr' else '_syn') + '.' + ext)
        if path.exists():
            row[ext] = {'path': str(path), 'sha256': c.sha(path), 'bytes': path.stat().st_size}
    persist(row)
    if not valid:
        raise RuntimeError('synthesis failed; preserve evidence')
    image = next(item['path'] for item in roms if item['relative_path'].endswith('boot_image.memh'))
    for name, command in [
        ('boot_audit', ['py', '-3', c.REPO / 'tools/audit_c10_boot_init.py', '--netlist', row['vm']['path'], '--image', image, '--out', c.EVIDENCE / 'BOOT_INIT.json', '--check-lanes']),
        ('timing_audit', ['py', '-3', c.REPO / 'tools/summarize_c10_synthesis_timing.py', '--report', row['snr']['path'], '--out', c.EVIDENCE / 'SYNTHESIS_TIMING.json'])]:
        check = c.step(OUT, name, command, 120)
        if check['exit_code']:
            raise RuntimeError(name)
    boot = c.read(c.EVIDENCE / 'BOOT_INIT.json')
    if boot['status'] != 'PASS_STATIC_USED_WORDS_INIT_PLANES_NOT_CONNECTIVITY_OR_BOARD':
        raise RuntimeError('actual mapped Boot INIT gate')
    row['status'] = 'PASS_SYNTHESIS_INIT_AUDITED'
    row['boot_audit_sha256'] = c.sha(c.EVIDENCE / 'BOOT_INIT.json')
    persist(row)
    print(row['status'], row['resources'], flush=True)


def physical(stage):
    gate()
    no_other_heavy()
    row = c.read(OUT / 'RESULT.json')
    for item in row['inputs'] + row['rom_inputs']:
        if c.sha(item['path']) != item['sha256']:
            raise RuntimeError('implementation source changed')
    for name in ['vm', 'adf', 'snr']:
        if c.sha(row[name]['path']) != row[name]['sha256']:
            raise RuntimeError('synth artifact changed')
    expected = {'dev_map': 'PASS_SYNTHESIS_INIT_AUDITED', 'place': 'PASS_DEV_MAP',
                'route': 'PASS_PLACE', 'route_optimize': 'PASS_ROUTE'}[stage]
    if row['status'] != expected or stage in row['stages']:
        raise RuntimeError('stage gate or repeated stage')
    r = row['resources']
    if r['drm'] > 260 or r['apm'] > 170 or r['lut'] > 60000 or r['ff'] > 52000:
        raise RuntimeError('unexpected resource growth')
    budget = {'dev_map': 6, 'place': 15, 'route': 30, 'route_optimize': 20}[stage]
    extra = ''
    if stage == 'dev_map':
        for name in ['cdc_boundaries.fdc', 'irq_boundary.fdc']:
            target = OUT / name
            shutil.copy2(c.REPO / 'experiments/vision_closure' / name, target)
            extra += 'add_constraint {' + target.as_posix() + '}\n'
            row.setdefault('closure_constraints', {})[str(target)] = c.sha(target)
        extra += 'set_option -options {input_db_file {' + row['adf']['path'].replace('\\', '/') + '} override_pcf true} [get_actions dev_map -of_objects [get_tasks pnr_1]]\n'
    extra += '''set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal optimize_routing_recovery true} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 100 fix_hold_violation_threshold_for_clk_tree 50} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
'''
    script = OUT / (stage + '.tcl')
    script.write_text('open_project {' + PROJECT.as_posix() + '}\nset_option max_threads 16\n' + extra +
        'launch_tasks [get_tasks pnr_1] -to_action ' + stage + '\n' +
        'set code [catch {wait_on_tasks [get_tasks pnr_1] -to_action ' + stage + ' -timeout ' + str(budget) + '} message]\n' +
        'puts "CLOSURE_STAGE_WAIT code=$code message=$message"\ncatch {stop_flow -all}\nsave_project\nif {$code} {exit 2}\nexit\n')
    row['status'] = 'RUNNING_' + stage.upper()
    persist(row)
    result = c.step(OUT, stage, [c.PDS, '-file', script], (budget + 2) * 60)
    log = (OUT / (stage + '.log')).read_text(errors='replace')
    title = {'dev_map': 'Device Map', 'place': 'Place', 'route': 'Route', 'route_optimize': 'Route Optimize'}[stage]
    valid = result['exit_code'] == 0 and states(PROJECT).get(title) == 'OK' and not re.search(r'(?m)^E:', log)
    valid = valid and not re.search(r'Executing\s*:\s*(?:compile|synthesize)\s', log)
    row['stages'][stage] = dict(result, project_state=states(PROJECT).get(title))
    row['status'] = ('PASS_' if valid else 'FAIL_') + stage.upper()
    row['physical_artifacts'] = [{'path': str(p), 'sha256': c.sha(p), 'bytes': p.stat().st_size}
        for p in (OUT / 'prj_tasks/pnr_1').rglob('*') if p.is_file() and p.suffix in ['.adf', '.cgs', '.plr', '.dmr']]
    persist(row)
    c.verify()
    print(row['status'], flush=True)
    if not valid:
        raise RuntimeError('stage failed; no automatic retry')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['synth', 'dev_map', 'place', 'route', 'route_optimize'])
    args = parser.parse_args()
    synth() if args.stage == 'synth' else physical(args.stage)
