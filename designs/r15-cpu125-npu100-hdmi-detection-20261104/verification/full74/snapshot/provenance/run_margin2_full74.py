"""Freeze and review the three selected margin2 sources in one nominal full74."""
import argparse
from datetime import datetime
from pathlib import Path
import shutil
import subprocess
import sys
from review_residual_exact import ROOT, INPUT, read, save, sha, body
from run_bottom_up_chain_batch import windows_path, long_path
from p125_environment import linux_path
from finish_margin2_quick import audit, SELECTED, FILENAMES

A = ROOT / 'analysis'
BUNDLE = A / 'P125_MARGIN2_SELECTED_20261027'
PRIOR = ROOT / 'results/20261027_123949_graph74_bottom_up_retire_c02_exact_window31_reader18_chain/RESULT.json'
VARIANT = 'bottom_up_margin2_three_exact'


def selected():
    selection = read(BUNDLE / 'SELECTION.json')
    for name, h in selection['selected_files_sha256'].items():
        assert sha(BUNDLE / name) == h
    for row in selection['selected']:
        r, m = audit(SELECTED[row['module']])
        assert r['target_pass'] and min(x['wns_ns'] for x in r['metrics']['setup']) > 2
        assert min(x['wns_ns'] for x in r['metrics']['hold']) >= 0
        assert sha(Path(row['screen'])) == row['screen_sha256']
        assert sha(Path(row['selected_source'])) == row['selected_source_sha256']
        for p, h in row['synthesis_evidence_sha256'].items():
            assert sha(Path(p)) == h
    old = (INPUT / 'rtl/p125_residual_ddr.sv').read_text()
    new = (BUNDLE / 'rtl/p125_residual_ddr.sv').read_text()
    for name in ['p125_residual_ddr', 'p125_residual_stream_pingpong']:
        assert body(old, name) == body(new, name)
    assert body(new, 'p125_residual_legacy_external') == body((SELECTED['legacy'] / 'candidate.sv').read_text(), 'p125_residual_legacy_external')
    assert sha(BUNDLE / 'rtl/silu.mem') == sha(ROOT / 'data/silu.mem') == '61564f9d43839811c402e5375496a7a1ea7d33963acd250fef7a01d9a3772c39'
    return selection


def prepare():
    selection = selected()
    prior = read(PRIOR)
    assert sha(PRIOR) == 'c686a7d9b0d2fe9e99b89457e24ae7dff0dbdad6be6aff4d80c9c604c2ede1b0'
    assert prior['CPU74_nominal_function_pass'] and prior['nominal_cycle_gate_pass']
    assert prior['prepared_source_manifest_sha256'] == sha(INPUT / 'INPUT_MANIFEST.json')
    batch = read(INPUT / 'INPUT_MANIFEST.json')
    out = A / (datetime.now().strftime('%Y%m%d_%H%M%S') + '_MARGIN2_THREE_FULL74_INPUT')
    out.mkdir()
    changed = []
    for row in batch['inputs']:
        original = windows_path(row['path'])
        assert sha(original) == row['sha256']
        source = original
        if row['role'] == 'rtl' and original.name in FILENAMES.values():
            source = BUNDLE / 'rtl' / original.name
            changed.append(original.name)
        dest = out / row['role'] / original.name
        dest.parent.mkdir(exist_ok=True)
        assert not dest.exists()
        shutil.copyfile(long_path(source), long_path(dest))
        assert sha(dest) == sha(source)
        row.update(path=linux_path(dest), previous_sha256=row['sha256'], sha256=sha(dest))
    assert set(changed) == set(FILENAMES.values())
    provenance = [(BUNDLE / 'SELECTION.json', 'margin2_selection.json'), (Path(__file__), 'run_margin2_full74.py')]
    provenance += [(p / 'RESULT.json', 'margin2_' + k + '_screen.json') for k, p in SELECTED.items()]
    for source, name in provenance:
        dest = out / 'provenance' / name
        assert not dest.exists()
        shutil.copyfile(source, dest)
        batch['inputs'].append(dict(path=linux_path(dest), sha256=sha(dest), role='provenance', original=str(source)))
    batch.update(variant=VARIANT, simulation_profiles=['nominal'], changed_from_prior=changed,
                 baseline_result=str(PRIOR), baseline_result_sha256=sha(PRIOR),
                 baseline_input_manifest=str(INPUT / 'INPUT_MANIFEST.json'), baseline_manifest_sha256=sha(INPUT / 'INPUT_MANIFEST.json'),
                 scope='Three margin2 local candidates, production nominal full74 only; parent timing must be refreshed.')
    save(out / 'INPUT_MANIFEST.json', batch)
    return out / 'INPUT_MANIFEST.json'


def review(manifest):
    selection = selected()
    batch = read(manifest)
    matches = [(p, read(p)) for p in (ROOT / 'results').glob('*_graph74_' + VARIANT + '/RESULT.json')
               if read(p).get('prepared_source_manifest_sha256') == sha(manifest)]
    assert len(matches) == 1
    path, rec = matches[0]
    prior = read(PRIOR)
    assert rec['result'] == 'pass_nominal_only' and rec['CPU74_nominal_function_pass'] and rec['nominal_cycle_gate_pass']
    assert rec['simulation_profiles'] == ['nominal'] and len(rec['measurements']) == 1
    for run in rec['runs']:
        assert run['exit_code'] == 0 and sha(path.parent / run['log']) == run['sha256']
    command = next(x['command'] for x in rec['runs'] if x['stage'] == 'compile0')
    previous = {(r['role'], Path(r['path']).name): r for r in read(INPUT / 'INPUT_MANIFEST.json')['inputs']}
    changed = []
    for row in batch['inputs']:
        source = windows_path(row['path'])
        assert sha(source) == row['sha256']
        if row['role'] != 'provenance':
            assert rec['source_sha256'][row['path']] == row['sha256']
            if row['role'] == 'rtl':
                assert row['path'] in command
            if row['sha256'] != previous[(row['role'], source.name)]['sha256']:
                assert row['role'] == 'rtl'
                changed.append(source.name)
    assert set(changed) == set(FILENAMES.values())
    assert {v for v in command if Path(v).suffix in ('.sv', '.v')} == {r['path'] for r in batch['inputs'] if r['role'] == 'rtl'}
    for value, identity in rec['source_sha256'].items():
        frozen = path.parent / 'source' / windows_path(value).relative_to(ROOT)
        assert sha(long_path(frozen)) == identity
    assert rec['independent_oracles'] == prior['independent_oracles']
    now, old = rec['measurements'][0], prior['measurements'][0]
    assert now['operator_checkpoints'] == old['operator_checkpoints']
    fields = ['ops', 'conv', 'raw32', 'quant', 'activated', 'useful', 'peak', 'DDR_aw', 'DDR_b', 'DDR_ar', 'detections', 'verified_bytes', 'source_oracle_preloaded']
    assert all(now[k] == old[k] for k in fields)
    assert now['cycles'] <= old['cycles'] == 5329783
    result = dict(schema='p125.margin2_joint_promotion.v1', status='pass_three_local_timing_and_exact_nominal_full74',
                  input_manifest=str(manifest), input_manifest_sha256=sha(manifest), full74=str(path), full74_sha256=sha(path),
                  baseline_result=str(PRIOR), baseline_result_sha256=sha(PRIOR), selected=selection['selected'],
                  changed_rtl=changed, all74_checkpoints_identical=True, independent_oracles_identical=True,
                  measurements={k: now[k] for k in ['cycles'] + fields}, cycle_delta=now['cycles'] - old['cycles'],
                  promotion=True, promotion_scope='Window, Retire and residual legacy local modules; production nominal workload',
                  parent_timing='Residual parent and Job require synthesis with these exact children',
                  stress='not_run', route='not_run', whole_NPU_timing_qualified=False, whole_NPU_resources_qualified=False)
    save(manifest.parent / 'REVIEW.json', result)
    print(str(manifest.parent / 'REVIEW.json'), flush=True)
    return result


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--review-manifest', type=Path)
    args = ap.parse_args()
    if args.review_manifest:
        review(args.review_manifest.resolve())
    else:
        manifest = prepare()
        print(manifest, flush=True)
        rc = subprocess.run([sys.executable, str(ROOT / 'tools/run_bottom_up_chain_batch.py'), '--input-manifest', str(manifest)]).returncode
        if rc:
            raise SystemExit(rc)
        review(manifest)
