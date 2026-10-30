"""Close the one final replay run without promoting a timeout to qualification."""
import json
from pathlib import Path
import re
import shutil
import subprocess

from run_c10_boot_placement import REPO, read, sha, write


ROOT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/k_replay_r1')
OUT = ROOT / 'full74_coverage_r3'
EVIDENCE = REPO / 'evidence/C10_K_REPLAY_SCREEN_20261030/r2'


def main():
    run = read(OUT / 'run.json')
    meta = read(OUT / 'PREPARED.json')
    text = (OUT / 'run.log').read_text(errors='replace')
    if run['exit_code'] != 124 or 'PASS P125_CPU74 ' in text or (OUT / 'RESULT.json').exists():
        raise RuntimeError('requires the retained final timeout, never overwrite a result')
    for group in ['rtl_sha256', 'payload_sha256']:
        for name, digest in meta[group].items():
            if sha(Path(name)) != digest:
                raise RuntimeError('qualified input changed: ' + name)
    ops = [int(n) for n in re.findall(r'CPU74_OP_PASS op=(\d+)', text)]
    if ops != list(range(71)) or 'K_REPLAY_CAUSAL_PREFIX overlap=31 pause=884 released=1' not in text:
        raise RuntimeError('unexpected first failure; inspect before classification')
    result = {
        'status': 'FAIL_FINAL_FULL74_BUDGET_NOT_NUMERICAL_COUNTEREXAMPLE',
        'run': run, 'candidate_sha256': meta['candidate_sha256'],
        'manifest_sha256': sha(OUT / 'PREPARED.json'), 'scope': meta['scope'],
        'checked_ops': ops, 'final_marker': False,
        'assertion_failures': re.findall(r'^.*(?:%Fatal|Assertion failed).*$', text, re.M),
        'causal_prefix': {'overlap': 31, 'pause_cycles': 884, 'released': True},
        'original_assertions_removed': False, 'last_operator': 70,
        'last_operator_report_cycles': 10277956,
        'missing': ['op71..73', 'final CPU completion', 'final Golden/detection accounting',
                    'all retirement and protocol report tasks', 'residency observer final flush'],
        'soc_synthesis': 'NOT_RUN_FUNCTIONAL_GATE_INCOMPLETE',
        'place': 'NOT_RUN', 'route': 'NOT_RUN_NOT_AUTHORIZED',
        'retry': 'NONE_THIS_TASK', 'production_rtl_changed': False,
    }
    write(OUT / 'RESULT.json', result)
    archive = EVIDENCE / 'coverage_r3'
    for name in ['RESULT.json', 'run.json', 'run.log', 'EXECUTABLE.json',
                 'generated_library_identity.log']:
        shutil.copy2(OUT / name, archive / name)
    prior = read(EVIDENCE / 'full74_initial_failure_r2/RESULT.json')
    prior_text = (EVIDENCE / 'full74_initial_failure_r2/run.log').read_text(errors='replace')
    prior_last = re.search(r'CPU74_OP_PASS op=73 cycles=(\d+)', prior_text)
    baseline = read(ROOT.parent / 'capture_fanout_r1/soc_synth_initialized/RESULT.json')
    old_module = {'lut': 14151, 'ff': 36572, 'apm': 515, 'drm': 0, 'lutram': 0}
    new_module = {'lut': 7069, 'ff': 4026, 'apm': 258, 'drm': 0, 'lutram': 224}
    decision = {
        'status': 'REJECT_DELIVERY_CANDIDATE_VALIDATION_INCOMPLETE',
        'reason': 'One final bounded run timed out after op70; no further Full74/SoC/Place/Route. Not proof that arithmetic or physical architecture is wrong.',
        'source_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO, text=True).strip(),
        'candidate_sha256': meta['candidate_sha256'],
        'module_measured': {'baseline': old_module, 'candidate': new_module,
                           'delta': {k: new_module[k] - old_module[k] for k in old_module}},
        'whole_soc_measured_delta': None, 'whole_soc_physical_gain': 'UNKNOWN_NOT_MEASURED',
        'frozen_soc_resources': baseline['resources'],
        'r2': {'status': prior['status'], 'checked_ops': len(prior['ops_numerically_checked']),
               'last_op_report_cycles': int(prior_last[1]) if prior_last else None,
               'numerical_checks_not_final_full74_pass': True},
        'r3': result,
        'cycle_comparison': {'qualified_full_graph_cycles_delta': None,
            'reason': 'R2 final coverage FAIL; R3 lacks final accounting. Do not present an approximate doubled runtime as a qualified measurement.'},
        'continuous_endpoint_frames': 'NOT_QUALIFIED_ONE_SHOT_UNCHANGED',
        'next_task_before_latest_architecture_request': 'One reproducible FreeRTOS full-SD-load then real C10 Full74 joint test, no stitched independent PASS claims',
        'sha256': {str(p): sha(p) for p in [OUT / 'RESULT.json', OUT / 'run.log',
                    OUT / 'PREPARED.json', EVIDENCE / 'full74_initial_failure_r2/RESULT.json',
                    EVIDENCE / 'read_only_prefix/RESULT.json', archive / 'probe.json']},
        'protected': 'Formal RTL, fanout128 physical baseline, V1, CPU175, main, upstream and every failed/successful database unchanged',
    }
    write(EVIDENCE / 'DECISION.json', decision)
    print(json.dumps({k: decision[k] for k in ['status', 'module_measured', 'whole_soc_measured_delta']}))


if __name__ == '__main__':
    main()
