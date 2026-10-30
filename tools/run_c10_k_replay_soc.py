"""One same-source whole-SoC synthesis; only a new exact Full74 can qualify it."""
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from compare_c10_capacity_mapping import parse
from run_c10_boot_placement import PDS, REPO, TOP, read, sha, write


EXP = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments')
ROOT = EXP / 'k_replay_r1'
MODULE = ROOT / 'compute_r2'
FULL = ROOT / 'full74_coverage_r3'
PRODUCERS = ROOT / 'frontends_r3'
BASE = EXP / 'capture_fanout_r1/soc_synth_initialized'
EVIDENCE = REPO / 'evidence/C10_K_REPLAY_SCREEN_20261030/r2'


def main():
    branch = subprocess.check_output(['git', 'branch', '--show-current'], cwd=REPO, text=True).strip()
    if branch != 'feat/d750-soc-p125-c10-integration':
        raise RuntimeError('wrong worktree branch')
    full = read(FULL / 'RESULT.json')
    manifest = read(FULL / 'PREPARED.json')
    module = read(MODULE / 'SYNTHESIS.json')
    directed = read(MODULE / 'DIRECTED.json')
    cross = read(MODULE / 'VERILATOR.json')
    producers = read(PRODUCERS / 'DIRECTED.json')
    if (full['status'] != 'PASS_NEW_FULL74_NUMERIC_GOLDEN'
            or module['status'] != 'PASS_MODULE_MAPPING_ONLY_FRONTEND_FULL74_PENDING'
            or not directed['status'].startswith('PASS_')
            or not cross['status'].startswith('PASS_')
            or producers['status'] != 'PASS_DIRECTED_ACTUAL_PRODUCERS_NOT_FULL74'
            or module['candidate_sha256'] != full['candidate_sha256']
            or directed['candidate_sha256'] != full['candidate_sha256']
            or full['manifest_sha256'] != sha(FULL / 'PREPARED.json')):
        raise RuntimeError('same-source numerical/module gates')
    for group in ['rtl_sha256', 'payload_sha256']:
        for path, digest in manifest[group].items():
            if sha(Path(path)) != digest:
                raise RuntimeError('qualified Full74 input changed ' + path)
    for path, digest in producers['input_sha256'].items():
        if sha(Path(path)) != digest:
            raise RuntimeError('qualified producer changed ' + path)
    baseline = read(BASE / 'RESULT.json')
    for row in baseline['inputs'] + baseline['rom_inputs']:
        if sha(Path(row['path'])) != row['sha256']:
            raise RuntimeError('protected baseline input changed ' + row['path'])

    overlays = {'P125AdaptiveCompute.sv': FULL / 'P125AdaptiveCompute.sv',
                'p125_rgb_frontend.sv': PRODUCERS / 'p125_rgb_frontend.sv',
                'p125_graph74_frontend.sv': PRODUCERS / 'p125_graph74_frontend.sv'}
    for name, path in overlays.items():
        if manifest['rtl_sha256'].get(str(path)) != sha(path):
            raise RuntimeError('Full74 did not use this exact overlay ' + name)
    # Every unchanged NPU dependency must match the functional simulation too.
    functional = {Path(p).name: digest for p, digest in manifest['rtl_sha256'].items()}
    stimuli = manifest.get('stimulus_only_overlays', {})
    if set(stimuli) != {'p125_graph74_prefix_shared.sv'}:
        raise RuntimeError('only the measured single consumer stimulus is allowed')
    for name, row in stimuli.items():
        qualified, original = Path(row['qualified_path']), Path(row['base_path'])
        instrument = Path(row['instrument_path'])
        if (sha(qualified) != row['qualified_sha256'] or sha(original) != row['base_sha256']
                or sha(instrument) != row['instrument_sha256']):
            raise RuntimeError('consumer stimulus identity changed')
        text = qualified.read_text()
        anchor = row['anchor'] + instrument.read_text()
        if text.count(anchor) != 1 or text.count(row['stimulated_connection']) != 1:
            raise RuntimeError('consumer stimulus reversal ambiguous')
        restored = text.replace(anchor, row['anchor']).replace(
            row['stimulated_connection'], row['original_connection'])
        if restored != original.read_text():
            raise RuntimeError('consumer stimulus changes production logic')
        functional[name] = row['base_sha256']
    for row in baseline['inputs']:
        path = Path(row['path'])
        if '/npu/p125_c10/' in path.as_posix() and path.name not in overlays:
            if functional.get(path.name) != row['sha256']:
                raise RuntimeError('NPU functional/physical dependency mismatch ' + path.name)

    out = ROOT / 'soc_synth_initialized'
    out.mkdir(exist_ok=False)
    template = (BASE / 'run.tcl').read_text(encoding='utf-8-sig')
    template, count = re.subn(r'create_project \{[^}]+\}',
                             'create_project {' + (out / 'capacity_soc.pds').as_posix() + '}',
                             template, count=1)
    if count != 1:
        raise RuntimeError('project anchor changed')
    for name, source in overlays.items():
        rows = [r for r in baseline['inputs'] if Path(r['path']).name == name]
        if len(rows) != 1:
            raise RuntimeError('ambiguous overlay ' + name)
        old = Path(rows[0]['path']).as_posix()
        if template.count(old) != 1:
            raise RuntimeError('ambiguous source substitution ' + name)
        target = out / name
        shutil.copy2(source, target)
        template = template.replace(old, target.as_posix())
    roms = []
    for row in baseline['rom_inputs']:
        target = out / row['relative_path']
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(row['path'], target)
        if sha(target) != row['sha256']:
            raise RuntimeError('ROM copy mismatch')
        roms.append(dict(row, path=str(target)))
    for action, minutes in [('compile', 6), ('synthesize', 24)]:
        wait = 'wait_on_tasks [get_tasks syn_1] -to_action ' + action
        if template.count(wait) != 1:
            raise RuntimeError('wait anchor changed')
        template = template.replace(wait,
            'if {[catch {' + wait + ' -timeout ' + str(minutes) + '} message]} {\n'
            ' puts "C10_K_REPLAY_SYNTH_BUDGET_STOP action=' + action + ' message=$message"\n'
            ' catch {stop_flow -all}\n save_project\n exit 2\n}')
    script = out / 'run.tcl'
    script.write_text(template)
    record = {
        'status': 'RUNNING_SYNTHESIS_ONLY', 'variant': 'WHOLE_K_REPLAY_TWO_PHYSICAL_TILES',
        'cpu_hz': 125000000, 'npu_hz': 50000000, 'enable_npu': 1,
        'boot_image_bound': True, 'formal_rtl_changed': False,
        'inputs': [{'kind': kind, 'path': p, 'sha256': sha(Path(p))}
                   for kind, p in re.findall(r'(?m)^add_(design|constraint) \{([^}]+)\}', template)],
        'rom_inputs': roms, 'resources_baseline': baseline['resources'],
        'full74_directory': str(FULL), 'full74_result_sha256': sha(FULL / 'RESULT.json'),
        'full74_counts': full['counts'], 'module_result_sha256': sha(MODULE / 'SYNTHESIS.json'),
        'module_candidate_sha256': module['candidate_sha256'],
        'overlay_sha256': {name: sha(path) for name, path in overlays.items()},
        'simulation_stimulus_only': stimuli,
        'script_sha256': sha(script), 'route_allowed': False,
        'stop_rule': 'One native-bounded synthesis. Require DRM<=392.5, APM saving>=240, FF saving>=25000, LUT<=baseline*1.03, LUTRAM<=11000, valid64KiB Boot INIT. No automatic Place/Route.'}
    write(out / 'RESULT.json', record)
    start = time.monotonic()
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
    passed = (code == 0 and len(resources) == 5 and 'Process "Synthesize" done.' in text
              and not errors and not re.search('Memory alloc failed|Program Error Out', text))
    record.update(status='PASS_SYNTHESIS_ONLY' if passed else 'FAIL_OR_INCOMPLETE',
                  seconds=round(time.monotonic() - start, 3), exit_code=code, pid=None,
                  resources=resources, initialization_errors=errors, log_sha256=sha(out / 'pds.log'))
    for ext in ['vm', 'adf', 'snr']:
        stem = TOP if ext == 'snr' else TOP + '_syn'
        path = out / ('prj_tasks/syn_1/synthesize/' + stem + '.' + ext)
        if path.exists():
            record[ext] = {'path': str(path), 'sha256': sha(path), 'bytes': path.stat().st_size}
    if passed:
        old = baseline['resources']
        record['deltas'] = {k: resources[k] - old[k] for k in resources}
        record['mapping_gate'] = (resources['drm'] <= 392.5 and resources['apm'] <= old['apm'] - 240
                                  and resources['ff'] <= old['ff'] - 25000
                                  and resources['lut'] <= old['lut'] * 1.03
                                  and resources['lutram'] <= 11000)
    write(out / 'RESULT.json', record)
    write(EVIDENCE / 'SOC_SYNTHESIS.json', record)
    if not passed or not record.get('mapping_gate'):
        raise RuntimeError('synthesis/mapping rejected; no Place')
    image = next(Path(r['path']) for r in roms if r['relative_path'].endswith('boot_image.memh'))
    subprocess.run(['py', '-3', str(REPO / 'tools/audit_c10_boot_init.py'),
                    '--netlist', record['vm']['path'], '--image', str(image),
                    '--out', str(EVIDENCE / 'BOOT_INIT_AUDIT.json'), '--check-lanes'], check=True)
    old, new = [parse(p / 'prj_tasks/syn_1/synthesize') for p in [BASE, out]]
    changes = [{'module_or_storage': name, 'baseline_drm': old['groups'].get(name, 0),
                'candidate_drm': new['groups'].get(name, 0)}
               for name in sorted(old['groups'].keys() | new['groups'].keys())
               if old['groups'].get(name, 0) != new['groups'].get(name, 0)]
    write(EVIDENCE / 'SOC_RAM_MAPPING.json', {'baseline': old, 'candidate': new,
          'changes': changes, 'net_delta': new['drm_equivalent'] - old['drm_equivalent']})
    subprocess.run(['py', '-3', str(REPO / 'tools/summarize_c10_synthesis_timing.py'),
                    '--report', record['snr']['path'], '--out', str(EVIDENCE / 'SOC_TIMING.json')], check=True)
    print(json.dumps({k: record[k] for k in ['status', 'seconds', 'resources', 'deltas', 'mapping_gate']}))


if __name__ == '__main__':
    main()
