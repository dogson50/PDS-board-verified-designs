"""One native row-tile whole-SoC synthesis and same-seed physical screen."""
import argparse
import importlib.util
from pathlib import Path
import re
import shutil
import subprocess
import time

spec = importlib.util.spec_from_file_location('native', Path(__file__).with_name('run.py'))
n = importlib.util.module_from_spec(spec)
spec.loader.exec_module(n)
BASE = n.OUT.parent / 'capture_fanout_r1/soc_synth_initialized'
OUT = n.OUT / 'soc_synth_initialized'
TOP = 'd750_b044_lcd_touch_integration'
read, write, sha, step = n.read, n.write, n.sha, n.step


def gate():
    result = read(n.EVIDENCE / 'NATIVE_r3_fault0.json')
    module = read(n.EVIDENCE / 'ENDPOINT_SYNTHESIS.json')
    if result['status'] != 'PASS_RTL_NATIVE_DMA_AXI_DDR' or module['status'] != 'PASS_PDS_NATIVE_ENDPOINT_NOT_SOC':
        raise RuntimeError('native graph/module qualification')
    if module['resources']['drm'] > 160 or module['resources']['apm'] > 180:
        raise RuntimeError('no useful endpoint area margin')
    for p, digest in result['inputs'].items():
        if sha(Path(p)) != digest:
            raise RuntimeError('native qualified source changed: ' + p)
    for p, digest in module['sources'].items():
        if sha(Path(p)) != digest:
            raise RuntimeError('synthesized endpoint changed: ' + p)
    return result, module


def synth():
    gate()
    baseline = read(BASE / 'RESULT.json')
    for row in baseline['inputs'] + baseline['rom_inputs']:
        if sha(Path(row['path'])) != row['sha256']:
            raise RuntimeError('protected baseline input changed: ' + row['path'])
    OUT.mkdir(exist_ok=False)
    template = (BASE / 'run.tcl').read_text(encoding='utf-8-sig')
    template, count = re.subn(r'create_project \{[^}]+\}', 'create_project {' + (OUT / 'capacity_soc.pds').as_posix() + '}', template, count=1)
    if count != 1:
        raise RuntimeError('project anchor')
    lines = []
    removed = []
    for line in template.splitlines():
        if line.startswith('add_design ') and ('/p125_c10/' in line or '/P125AdaptiveCompute.sv}' in line):
            removed.append(line)
        else:
            lines.append(line)
    template = '\n'.join(lines) + '\n'
    module = read(n.EVIDENCE / 'ENDPOINT_SYNTHESIS.json')
    sources = [Path(p) for p in module['sources'] if p.endswith(('.sv', '.v'))]
    anchor = 'add_constraint '
    at = template.index(anchor)
    template = template[:at] + ''.join('add_design {' + p.as_posix() + '} -library work\n' for p in sources) + template[at:]
    roms = []
    for row in baseline['rom_inputs']:
        target = OUT / row['relative_path']
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(row['path'], target)
        if sha(target) != row['sha256']:
            raise RuntimeError('ROM copy changed')
        roms.append(dict(row, path=str(target)))
    for action, minutes in [('compile', 6), ('synthesize', 24)]:
        old = 'wait_on_tasks [get_tasks syn_1] -to_action ' + action
        if template.count(old) != 1:
            raise RuntimeError('bounded wait anchor')
        template = template.replace(old, 'if {[catch {' + old + ' -timeout ' + str(minutes) + '} message]} {\n puts "VISION_SOC_BUDGET_STOP $message"\n catch {stop_flow -all}\n save_project\n exit 2\n}')
    script = OUT / 'run.tcl'
    script.write_text(template)
    inputs = [{'kind': kind, 'path': p, 'sha256': sha(Path(p))} for kind, p in re.findall(r'(?m)^add_(design|constraint) \{([^}]+)\}', template)]
    preserved = [row for row in baseline['inputs'] if '/p125_c10/' not in row['path'] and not row['path'].endswith('/P125AdaptiveCompute.sv')]
    if any(row not in inputs for row in preserved):
        raise RuntimeError('CPU/Cache/Boot/DDR/SD/Camera/IO/PLL/FDC input was changed')
    record = {'status': 'RUNNING_SYNTHESIS_ONLY', 'variant': 'STATIC_GRAPH_ROW_REUSE_M16_NATIVE',
        'cpu_hz': 125000000, 'npu_hz': 50000000, 'enable_npu': 1, 'boot_image_bound': True,
        'inputs': inputs, 'rom_inputs': roms, 'removed_old_npu_design_entries': removed,
        'protected_non_npu_inputs_unchanged': len(preserved), 'baseline_resources': baseline['resources'],
        'functional_result': str(n.EVIDENCE / 'NATIVE_r3_fault0.json'),
        'functional_result_sha256': sha(n.EVIDENCE / 'NATIVE_r3_fault0.json'),
        'module_result_sha256': sha(n.EVIDENCE / 'ENDPOINT_SYNTHESIS.json'), 'script_sha256': sha(script),
        'scope': 'SYNTHESIS_ONLY_NOT_CPU_FIRMWARE_OR_PHYSICAL_QUALIFICATION', 'route': 'NOT_STARTED',
        'stop': 'single synth; compile6min/synth24min; no Place on INIT error or no useful area margin'}
    write(OUT / 'RESULT.json', record)
    row = step(OUT, 'pds', [n.base.PDS, '-file', script], 1900)
    log = (OUT / 'pds.log').read_text(errors='replace')
    record.update(status='PASS_SYNTHESIS_ONLY', seconds=row['seconds'], exit_code=row['exit_code'], resources=n.resource_values(log),
        log_sha256=sha(OUT / 'pds.log'), initialization_errors=[])
    record['deltas'] = {key: value - baseline['resources'][key] for key, value in record['resources'].items()}
    for ext in ['vm', 'adf', 'snr']:
        path = OUT / ('prj_tasks/syn_1/synthesize/' + TOP + ('' if ext == 'snr' else '_syn') + '.' + ext)
        record[ext] = {'path': str(path), 'sha256': sha(path), 'bytes': path.stat().st_size}
    write(OUT / 'RESULT.json', record)
    write(n.EVIDENCE / 'SOC_SYNTHESIS.json', record)
    audit()
    print(record['resources'], flush=True)


def audit():
    record = read(OUT / 'RESULT.json')
    if record['status'] != 'PASS_SYNTHESIS_ONLY':
        raise RuntimeError('synthesis result')
    for row in record['inputs'] + record['rom_inputs']:
        if sha(Path(row['path'])) != row['sha256']:
            raise RuntimeError('post-synth input changed')
    image = next(r['path'] for r in record['rom_inputs'] if r['relative_path'].endswith('boot_image.memh'))
    for name, command in [
        ('boot_audit', ['py', '-3', n.REPO / 'tools/audit_c10_boot_init.py', '--netlist', record['vm']['path'], '--image', image, '--out', n.EVIDENCE / 'BOOT_INIT_AUDIT.json', '--check-lanes']),
        ('ram_audit', ['py', '-3', n.REPO / 'tools/compare_c10_capacity_mapping.py', '--baseline', BASE / 'prj_tasks/syn_1/synthesize', '--candidate', OUT / 'prj_tasks/syn_1/synthesize', '--out', n.EVIDENCE / 'SOC_RAM_MAPPING.json']),
        ('timing_audit', ['py', '-3', n.REPO / 'tools/summarize_c10_synthesis_timing.py', '--report', record['snr']['path'], '--out', n.EVIDENCE / 'SOC_TIMING.json'])]:
        step(OUT, name, command, 120)


def place():
    gate()
    result = read(OUT / 'RESULT.json')
    boot = read(n.EVIDENCE / 'BOOT_INIT_AUDIT.json')
    if boot['status'] != 'PASS_STATIC_USED_WORDS_INIT_PLANES_NOT_CONNECTIVITY_OR_BOARD' or boot['netlist_sha256'] != result['vm']['sha256']:
        raise RuntimeError('Boot INIT gate')
    r = result['resources']
    if result['status'] != 'PASS_SYNTHESIS_ONLY' or r['drm'] > 350 or r['apm'] > 250 or r['lut'] > 102318 or r['ff'] > 100719:
        raise RuntimeError('system area margin insufficient')
    for row in result['inputs'] + result['rom_inputs']:
        if sha(Path(row['path'])) != row['sha256']:
            raise RuntimeError('synthesis source changed')
    out = n.OUT / 'placement_r1'
    out.mkdir(exist_ok=False)
    project = OUT / 'capacity_soc.pds'
    shutil.copy2(project, out / 'project_before_place.pds')
    adf = Path(result['adf']['path'])
    record = {'status': 'RUNNING', 'scope': 'SAME_SEED5_DECON1_PLACE_ONLY', 'seed': 5, 'decongestion': 1,
        'synth_adf_sha256': sha(adf), 'synthesis_result_sha256': sha(OUT / 'RESULT.json'), 'stages': {}, 'route': 'NOT_STARTED'}
    write(out / 'RESULT.json', record)
    from run_c10_boot_placement import states
    for stage, budget, title in [('dev_map', 6, 'Device Map'), ('place', 15, 'Place')]:
        script = out / (stage + '.tcl')
        script.write_text('''open_project {%s}
set_option max_threads 16
set_option -options {input_db_file {%s} override_pcf true} [get_actions dev_map -of_objects [get_tasks pnr_1]]
set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks pnr_1] -to_action %s
set code [catch {wait_on_tasks [get_tasks pnr_1] -to_action %s -timeout %d} message]
puts "VISION_PLACE_WAIT code=$code message=$message"
catch {stop_flow -all}
save_project
if {$code} {exit 2}
exit
''' % (project.as_posix(), adf.as_posix(), stage, stage, budget))
        row = step(out, stage, [n.base.PDS, '-file', script], (budget + 2) * 60)
        state = states(project).get(title)
        text = (out / (stage + '.log')).read_text(errors='replace')
        if state != 'OK' or 'Executing : synthesize' in text or sha(adf) != record['synth_adf_sha256']:
            raise RuntimeError('stage not qualified or unexpectedly changed synthesis')
        record['stages'][stage] = dict(row, state=state)
        record['status'] = 'PASS_' + stage.upper() + '_ONLY'
        write(out / 'RESULT.json', record)
    for ext in ['adf', 'plr', 'cgs', 'dmr']:
        paths = list((OUT / 'prj_tasks/pnr_1').rglob('*.' + ext))
        record[ext] = [{'path': str(p), 'sha256': sha(p)} for p in paths]
    write(out / 'RESULT.json', record)
    write(n.EVIDENCE / 'PLACEMENT.json', record)


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage', choices=['synth', 'audit', 'place'])
    args = p.parse_args()
    {'synth': synth, 'audit': audit, 'place': place}[args.stage]()
