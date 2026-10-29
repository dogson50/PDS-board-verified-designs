"""One density-expansion experiment on the initialized netlist, without synthesis or Route."""
import json
from pathlib import Path
import re
import subprocess
import time

from run_c10_boot_placement import PDS, REPO, ROOT, TOP, read, sha, states, write


def main():
    if subprocess.check_output(['git', 'branch', '--show-current'], cwd=REPO, text=True).strip() != 'feat/d750-soc-p125-c10-integration':
        raise RuntimeError('wrong branch')
    synth = ROOT / 'soc_synth_initialized_r1'
    prior = read(ROOT / 'placement_initialized_r1/RESULT.json')
    source = read(synth / 'RESULT.json')
    init = read(REPO / 'evidence/C10_BOOT_READ_PORTS_20261029/BOOT_INIT_FIXED_AUDIT.json')
    vm = synth / f'prj_tasks/syn_1/synthesize/{TOP}_syn.vm'
    adf = synth / f'prj_tasks/syn_1/synthesize/{TOP}_syn.adf'
    if (prior.get('active_stage') or prior['status'] != 'PASS_PLACE_ONLY'
            or source['status'] != 'PASS_SYNTHESIS_ONLY' or source['resources']['drm'] > 395
            or init['status'] != 'PASS_STATIC_USED_WORDS_INIT_PLANES_NOT_CONNECTIVITY_OR_BOARD'
            or init['netlist_sha256'] != sha(vm) or sha(adf) != prior['syn_adf_sha256']):
        raise RuntimeError('initialized netlist/placement gates not met')
    for row in source['inputs'] + source['rom_inputs']:
        if sha(Path(row['path'])) != row['sha256']:
            raise RuntimeError('input changed: ' + row['path'])
    out = ROOT / 'placement_decon3_r1'
    out.mkdir(exist_ok=False)
    project = out / 'decon3.pds'
    template = (synth / 'run.tcl').read_text(encoding='utf-8-sig').split('launch_tasks [get_tasks syn_1]', 1)[0]
    template, count = re.subn(r'create_project \{[^}]+\}', 'create_project {' + project.as_posix() + '}', template, count=1)
    if count != 1 or 'launch_tasks' in template:
        raise RuntimeError('cannot isolate project setup from synthesis')
    (out / 'create.tcl').write_text(template + '\nsave_project\nexit\n', encoding='utf-8')
    record = {'scope': 'ONE_VARIABLE_PLACEMENT_DIAGNOSIS_NOT_ROUTE_STA_BITSTREAM_BOARD',
              'status': 'RUNNING', 'hypothesis': 'Density expansion separates compute/runtime/prefix hotspots without RTL or latency changes',
              'single_change': {'plc_decongestion': [1, 3]}, 'seed': 5, 'seed_sweep': False,
              'cpu_hz': 125000000, 'npu_hz': 50000000,
              'syn_adf': str(adf), 'syn_adf_sha256': sha(adf), 'resources_synthesis': source['resources'],
              'source_result_sha256': sha(synth / 'RESULT.json'),
              'boot_init_audit_sha256': sha(REPO / 'evidence/C10_BOOT_READ_PORTS_20261029/BOOT_INIT_FIXED_AUDIT.json'),
              'constraints_changed': False, 'route_allowed': False, 'stages': {},
              'stop_rule': 'Place budget15min; reject if worst congestion is not reduced by20percent or wire length grows over20percent; even improvement is not Route authorization or STA PASS'}
    result = out / 'RESULT.json'
    write(result, record)
    for stage, budget in (('create', 1), ('dev_map', 6), ('place', 15)):
        script = out / (stage + '.tcl')
        if stage != 'create':
            script.write_text(f'''open_project {{{project.as_posix()}}}
set_option max_threads 16
set_option -options {{input_db_file {{{adf.as_posix()}}} override_pcf true}} [get_actions dev_map -of_objects [get_tasks pnr_1]]
set_option -options {{strategy 0}} [get_tasks pnr_1]
set_option -options {{gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false}} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {{mode normal plc_decongestion 3 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable}} [get_actions place -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks pnr_1] -to_action {stage}
set code [catch {{wait_on_tasks [get_tasks pnr_1] -to_action {stage} -timeout {budget}}} message]
puts "DIAGNOSTIC_WAIT stage={stage} code=$code message=$message"
catch {{stop_flow -all}} message
save_project
exit
''', encoding='utf-8')
        started = time.monotonic()
        record['active_stage'] = stage
        write(result, record)
        log = out / (stage + '.log')
        print(f'START {stage} budget_minutes={budget}', flush=True)
        with log.open('wb') as stream:
            process = subprocess.Popen([str(PDS), '-file', str(script)], cwd=out,
                                       stdout=stream, stderr=subprocess.STDOUT)
            record['pds_pid'] = process.pid
            write(result, record)
            code = process.wait()
        text = log.read_text(errors='replace')
        title = {'dev_map': 'Device Map', 'place': 'Place'}.get(stage)
        action_state = states(project).get(title) if title else None
        unexpected = bool(re.search(r'Executing : synthesize|Action synthesize:|Executing : route\b|Action route:', text))
        passed = code == 0 and (not title or action_state == 'OK') and not unexpected
        record['stages'][stage] = {'seconds': round(time.monotonic() - started, 3),
                                   'exit_code': code, 'project_action_state': action_state,
                                   'budget_minutes': budget, 'unexpected_synthesis_or_route': unexpected,
                                   'status': 'PASS' if passed else 'FAIL_OR_BUDGET_STOP',
                                   'script_sha256': sha(script), 'log_sha256': sha(log)}
        record.update(active_stage=None, pds_pid=None, status='PASS_PLACE_ONLY' if stage == 'place' and passed else 'RUNNING' if passed else 'FAIL_OR_BUDGET_STOP')
        write(result, record)
        print(json.dumps(record['stages'][stage]), flush=True)
        if not passed:
            return 1
    if sha(adf) != record['syn_adf_sha256']:
        raise RuntimeError('source SYN ADF changed')
    placed = out / f'prj_tasks/pnr_1/place_route/{TOP}_plc.adf'
    record['placed_adf'] = {'path': str(placed), 'sha256': sha(placed), 'bytes': placed.stat().st_size}
    write(result, record)
    print('COMPLETE_NO_ROUTE_OR_BITSTREAM', flush=True)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
