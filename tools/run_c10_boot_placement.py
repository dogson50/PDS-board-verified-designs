"""Reuse the qualified SYN ADF for one bounded placement, without Route."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import time
import xml.etree.ElementTree as ET


PDS = Path('A:/pango/PDS_2025.2-ads/bin/pds_shell.exe')
REPO = Path(__file__).resolve().parents[1]
ROOT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1')
TOP = 'd750_b044_lcd_touch_integration'


def sha(path):
    digest = hashlib.sha256()
    with path.open('rb') as source:
        for block in iter(lambda: source.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def read(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def write(path, data):
    path.write_text(json.dumps(data, indent=2) + '\n', encoding='utf-8')


def states(project):
    return {node.get('title'): node.find('state').get('value')
            for node in ET.parse(project).iter('action')
            if node.find('state') is not None}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--stage', choices=['both', 'dev_map', 'place'], default='both')
    ap.add_argument('--synth-dir', type=Path, required=True)
    ap.add_argument('--out-dir', type=Path, required=True)
    ap.add_argument('--mapping', type=Path, required=True)
    ap.add_argument('--init-audit', type=Path, required=True)
    ap.add_argument('--candidate-root', type=Path, default=ROOT)
    args = ap.parse_args()
    branch = subprocess.check_output(['git', 'branch', '--show-current'], cwd=REPO, text=True).strip()
    if branch != 'feat/d750-soc-p125-c10-integration':
        raise RuntimeError('wrong branch')
    synth = args.synth_dir.resolve()
    out = args.out_dir.resolve()
    candidate_root = args.candidate_root.resolve()
    capture_root = ROOT.parent / 'capture_fanout_r1'
    operand_root = ROOT.parent / 'operand_groups_r1'
    serial_root = ROOT.parent / 'serial_retire_r1'
    folded_root = ROOT.parent / 'folded_mac_feedback_r1'
    replay_root = ROOT.parent / 'k_replay_r1'
    if candidate_root not in (ROOT, capture_root, operand_root, serial_root, folded_root, replay_root) or synth.parent != candidate_root or out.parent != candidate_root:
        raise RuntimeError('physical experiment must stay in an audited isolated candidate')
    result = read(synth / 'RESULT.json')
    full_path = ((Path(result['full74_directory']) / 'RESULT.json') if candidate_root in (folded_root, replay_root) else
                 (serial_root / 'full74_r2/RESULT.json') if candidate_root == serial_root else
                 (candidate_root if candidate_root in (operand_root, folded_root) else ROOT) / 'full74/RESULT.json')
    full = read(full_path)
    mapping = read(args.mapping)
    init = read(args.init_audit)
    vm = synth / f'prj_tasks/syn_1/synthesize/{TOP}_syn.vm'
    full_status = ('PASS_NEW_FULL74_NUMERIC_GOLDEN' if candidate_root == replay_root else
                   'PASS_NEW_FULL74_GOLDEN' if candidate_root == folded_root else 'PASS')
    if (result['status'] != 'PASS_SYNTHESIS_ONLY' or full['status'] != full_status
            or result['resources']['drm'] > 395
            or mapping['candidate']['drm_equivalent'] != result['resources']['drm']):
        raise RuntimeError('functional/resource gate not met')
    if (not result.get('boot_image_bound') or result.get('initialization_errors')
            or init['status'] != 'PASS_STATIC_USED_WORDS_INIT_PLANES_NOT_CONNECTIVITY_OR_BOARD'
            or init['netlist_sha256'] != sha(vm)
            or mapping['candidate']['netlist_sha256'] != sha(vm)):
        raise RuntimeError('mapped Boot initialization gate not met for this exact netlist')
    if candidate_root == capture_root:
        capture = read(REPO / 'evidence/C10_CAPTURE_FANOUT_20261029/SOC_CAPTURE_MAPPING.json')
        control = read(capture_root / 'control_test_r2/RESULT.json')
        if (capture['status'] != 'PASS_SOC_CAPTURE_SPLIT' or capture['vm_sha256'] != sha(vm)
                or control['status'] != 'PASS_CONTROL_4STATE_59049_CASES'
                or result.get('variant') != 'CAPTURE_ENABLE_LOCAL_FANOUT128'):
            raise RuntimeError('local capture mapping/control gate not met')
    if candidate_root == operand_root:
        module = read(operand_root / 'module_synth/RESULT.json')
        operand_map = read(REPO / 'evidence/C10_OPERAND_GROUPS_20261029/SOC_OPERAND_CONNECTIVITY.json')
        compute = synth / 'P125AdaptiveCompute.sv'
        if (result.get('variant') != 'B_OPERAND_FOUR_ROW_GROUPS'
                or not result.get('mapping_gate') or not module.get('mapping_gate')
                or result['new_mapped_b_registers'] < 1536
                or result['resources']['apm'] != 569
                or not operand_map['pass'] or operand_map['netlist_sha256'] != sha(vm)
                or result['full74_result_sha256'] != sha(full_path)
                or full['sha256'] != sha(compute)):
            raise RuntimeError('same-source Operand Full74/mapping gate not met')
    if candidate_root == serial_root:
        module = read(serial_root / 'module_synth/RESULT.json')
        compute = synth / 'P125AdaptiveCompute.sv'
        directed = read(REPO / 'evidence/C10_SERIAL_RETIRE_20261029/DIRECTED.json')
        if (result.get('variant') != 'SERIAL_DRAINED_ACCUMULATOR_RETIREMENT'
                or not result.get('mapping_gate') or result.get('mapped_shadow_ff') != 0
                or module['status'] != 'PASS_MODULE_MAPPING_ELIGIBLE_FULL74'
                or not directed['status'].startswith('PASS_') or directed['candidate_sha256'] != sha(compute)
                or result['resources']['drm'] > 392.5 or result['resources']['apm'] != 569
                or result['deltas']['ff'] > -25000
                or result['full74_result_sha256'] != sha(full_path) or full['sha256'] != sha(compute)
                or full['overrides_sha256']['tb_graph74_freertos.sv'] != sha(serial_root / 'serial_full74_test/tb_graph74_freertos.sv')):
            raise RuntimeError('same-source serial retirement functional/mapping gate not met')
    if candidate_root == folded_root:
        module = read(folded_root / 'compute/SYNTHESIS.json')
        directed = read(folded_root / 'compute/DIRECTED.json')
        compute = synth / 'P125AdaptiveCompute.sv'
        cell = synth / 'c10_folded_mac2.sv'
        if (result.get('variant') != 'TWO_ROW_APM_Z_FEEDBACK_FOLDING'
                or not result.get('mapping_gate') or result['resources']['apm'] > 313
                or result['resources']['drm'] > 392.5
                or module['status'] != 'PASS_MODULE_MAPPING_ELIGIBLE_FULL74'
                or directed['status'] != 'PASS_DIRECTED_FULL_COMPUTE_TRANSACTION_EQUIVALENT'
                or full['candidate_sha256'] != sha(compute) or full['cell_sha256'] != sha(cell)
                or module['candidate_sha256'] != sha(compute) or module['cell_sha256'] != sha(cell)
                or result['full74_result_sha256'] != sha(full_path)):
            raise RuntimeError('same-source folded Compute Full74/mapping gate not met')
    if candidate_root == replay_root:
        module = read(replay_root / 'compute_r2/SYNTHESIS.json')
        producers = read(replay_root / 'frontends_r3/DIRECTED.json')
        manifest = read(full_path.parent / 'PREPARED.json')
        if (result.get('variant') != 'WHOLE_K_REPLAY_TWO_PHYSICAL_TILES'
                or not result.get('mapping_gate') or result['resources']['apm'] > 329
                or result['resources']['drm'] > 392.5 or result['deltas']['ff'] > -25000
                or module['status'] != 'PASS_MODULE_MAPPING_ONLY_FRONTEND_FULL74_PENDING'
                or producers['status'] != 'PASS_DIRECTED_ACTUAL_PRODUCERS_NOT_FULL74'
                or module['candidate_sha256'] != full['candidate_sha256']
                or result['full74_result_sha256'] != sha(full_path)
                or full['manifest_sha256'] != sha(full_path.parent / 'PREPARED.json')):
            raise RuntimeError('same-source whole-K replay functional/mapping gate not met')
        for name, digest in result['overlay_sha256'].items():
            if sha(synth / name) != digest:
                raise RuntimeError('whole-K replay synthesized overlay changed ' + name)
        for group in ['rtl_sha256', 'payload_sha256']:
            for path, digest in manifest[group].items():
                if sha(Path(path)) != digest:
                    raise RuntimeError('whole-K replay qualified input changed ' + path)
    for row in result['inputs']:
        if sha(Path(row['path'])) != row['sha256']:
            raise RuntimeError('synthesis input changed: ' + row['path'])
    for row in result['rom_inputs']:
        if sha(Path(row['path'])) != row['sha256']:
            raise RuntimeError('synthesis ROM changed: ' + row['path'])
    boot = next(row for row in result['rom_inputs'] if row['relative_path'].endswith('boot_image.memh'))
    if boot['sha256'] != init['image_sha256']:
        raise RuntimeError('mapped Boot audit uses a different image')
    project = synth / 'capacity_soc.pds'
    adf = synth / f'prj_tasks/syn_1/synthesize/{TOP}_syn.adf'
    syn_sha = sha(adf)
    if candidate_root in (folded_root, replay_root):
        manifest = read(full_path.parent / 'PREPARED.json')
        rtl_key = 'rtl_sha256' if candidate_root == replay_root else 'rtl_inputs_sha256'
        boot_sources = [(p, digest) for p, digest in manifest[rtl_key].items() if p.endswith('soc_boot_sram.v')]
        if len(boot_sources) != 1 or sha(ROOT / 'soc_boot_sram.v') != boot_sources[0][1]:
            raise RuntimeError('Folded Full74 Boot source changed')
    elif sha(ROOT / 'soc_boot_sram.v') != full['overrides_sha256']['soc_boot_sram.v']:
        raise RuntimeError('Full74 source changed')
    pnr = synth / 'prj_tasks/pnr_1'
    if args.stage != 'place':
        if out.exists() or pnr.exists():
            raise RuntimeError('refusing to repeat physical experiment')
        out.mkdir()
        shutil.copy2(project, out / 'synthesis_project_before_placement.pds')
    elif not out.exists() or states(project).get('Device Map') != 'OK':
        raise RuntimeError('placement resume requires a completed device map')
    record_path = out / 'RESULT.json'
    record = read(record_path) if record_path.exists() else {
        'scope': 'PLACEMENT_DIAGNOSTIC_NOT_ROUTE_STA_BITSTREAM_BOARD',
        'status': 'RUNNING', 'cpu_hz': 125000000, 'npu_hz': 50000000,
        'resources_synthesis': result['resources'], 'syn_adf': str(adf),
        'syn_adf_sha256': syn_sha, 'synthesis_result_sha256': sha(synth / 'RESULT.json'),
        'full74_result_sha256': sha(full_path),
        'mapping_sha256': sha(args.mapping), 'init_audit_sha256': sha(args.init_audit),
        'boot_init_scope': init['status'],
        'seed': 5, 'seed_sweep': False, 'constraints_changed': False,
        'route_authorized_by_this_script': False, 'stages': {},
        'stop_method': 'PDS wait_on_tasks timeout then native stop_flow -all in candidate project only',
    }
    stages = ['dev_map', 'place'] if args.stage == 'both' else [args.stage]
    for stage in stages:
        if stage in record['stages']:
            raise RuntimeError('refusing to repeat stage: ' + stage)
        budget = 6 if stage == 'dev_map' else 15
        script = out / f'{stage}.tcl'
        common = f'''open_project {{{project.as_posix()}}}
set_option max_threads 16
set_option -options {{input_db_file {{{adf.as_posix()}}} override_pcf true}} [get_actions dev_map -of_objects [get_tasks pnr_1]]
set_option -options {{strategy 0}} [get_tasks pnr_1]
set_option -options {{gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false}} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {{mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable}} [get_actions place -of_objects [get_tasks pnr_1]]
set started [clock seconds]
launch_tasks [get_tasks pnr_1] -to_action {stage}
set wait_code [catch {{wait_on_tasks [get_tasks pnr_1] -to_action {stage} -timeout {budget}}} wait_message]
puts "DIAGNOSTIC_WAIT stage={stage} code=$wait_code elapsed=[expr {{[clock seconds]-$started}}] message=$wait_message"
set stop_code [catch {{stop_flow -all}} stop_message]
puts "DIAGNOSTIC_STOP code=$stop_code message=$stop_message"
save_project
exit
'''
        script.write_text(common, encoding='utf-8')
        record['active_stage'] = stage
        write(record_path, record)
        started = time.monotonic()
        print(f'START {stage} budget_minutes={budget} syn_adf={syn_sha}', flush=True)
        log = out / f'{stage}.log'
        with log.open('wb') as stream:
            process = subprocess.Popen([str(PDS), '-file', str(script)], cwd=out,
                                       stdout=stream, stderr=subprocess.STDOUT)
            record['pds_pid'] = process.pid
            write(record_path, record)
            code = process.wait()
        current = states(project)
        title = 'Device Map' if stage == 'dev_map' else 'Place'
        text = log.read_text(errors='replace')
        passed = code == 0 and current.get(title) == 'OK'
        if sha(adf) != syn_sha:
            raise RuntimeError('SYN database unexpectedly changed')
        record['stages'][stage] = {
            'status': 'PASS_' + stage.upper() + '_ONLY' if passed else 'FAIL_OR_BUDGET_STOP_NOT_ROUTE_FAIL',
            'seconds': round(time.monotonic() - started, 3), 'exit_code': code,
            'budget_minutes': budget, 'project_action_state': current.get(title),
            'log_sha256': sha(log), 'script_sha256': sha(script),
            'unexpected_synthesis': bool('Executing : synthesize' in text or 'Action synthesize:' in text),
        }
        record['status'] = record['stages'][stage]['status']
        record['active_stage'] = None
        record['pds_pid'] = None
        write(record_path, record)
        print(json.dumps(record['stages'][stage]), flush=True)
        if not passed or record['stages'][stage]['unexpected_synthesis']:
            raise SystemExit(1)
    placed = pnr / f'place_route/{TOP}_plc.adf'
    if placed.exists():
        record['placed_adf'] = {'path': str(placed), 'sha256': sha(placed), 'bytes': placed.stat().st_size}
        write(record_path, record)
    print('COMPLETE_NO_ROUTE_OR_BITSTREAM', flush=True)


if __name__ == '__main__':
    main()
