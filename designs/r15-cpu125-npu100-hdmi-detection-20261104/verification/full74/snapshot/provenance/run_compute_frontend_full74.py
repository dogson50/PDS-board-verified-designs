"""Freeze and verify one nominal full74 with promoted Compute and Frontend."""
import argparse
from datetime import datetime
from pathlib import Path
import shutil
import subprocess
import sys

from review_residual_exact import ROOT, read, save, sha
from run_bottom_up_chain_batch import windows_path, long_path
from p125_environment import contract, linux_path
from p125_execution_lease import serial_lease
from run_upsample_exact import execute
from run_sppf_stream_exact import parse_snr

A = ROOT / 'analysis'
CURRENT = A / '20261027_145957_JOB_MARGIN2_FULL74_INPUT'
PRIOR = ROOT / 'results/20261027_150026_graph74_bottom_up_job_margin2_stride/RESULT.json'
FRONT = A / '20261027_165227_FRONTEND_PRODUCTION_B14096_EXTERNAL1_THREADS4'
SHARED = A / '20261027_052440_MODULE_p125_shared_compute4_bound_adaptive_threads4'
VARIANT = 'bottom_up_compute_frontend_integrated'
REPLACEMENTS = {
    'P125AdaptiveCompute.sv': (SHARED / 'rtl/P125AdaptiveCompute.sv', 'bd5bfe76dcbad73b7e36abe95fd3768f01dfcbaa2a026d9a8a7cedf9e5d7345e'),
    'p125_graph74_frontend.sv': (FRONT / 'rtl/p125_graph74_frontend.sv', 'f393d1295a31f5981335306869da71782a8efb60060b41a936e228acc05278a5'),
}


def audit_local():
    front = read(FRONT / 'RESULT.json')
    assert front['timing_pass'] and front['configuration']['parameters'] == dict(MAX_GROUPS=144, B0_WORDS=9216, B1_WORDS=4096, EXTERNAL_UPPER=1)
    assert sha(FRONT / 'INPUT_MANIFEST.json') == front['input_manifest_sha256']
    for name, digest in read(FRONT / 'INPUT_MANIFEST.json')['files_sha256'].items():
        assert sha(FRONT / name) == digest
    assert sha(Path(front['snr'])) == front['snr_sha256'] and parse_snr(Path(front['snr'])) == front['metrics']
    shared = read(SHARED / 'MODULE_SYNTHESIS_RESULT.json')
    assert sha(SHARED / 'rtl/p125_shared_compute4.sv') == sha(CURRENT / 'rtl/p125_shared_compute4.sv') == shared['source']['parent_sha256']
    for name in ['bbl_mac2_s8_exact.sv', 'bbl_mac2_s8_apm.sv']:
        assert sha(SHARED / 'rtl' / name) == sha(CURRENT / 'rtl' / name)
    assert sha(FRONT / 'rtl/p125_post_stream.sv') == sha(CURRENT / 'rtl/p125_post_stream.sv')
    metric = parse_snr(Path(shared['evidence']['snr']))
    assert min(x['wns_ns'] for x in metric['setup']) >= 1 and min(x['wns_ns'] for x in metric['hold']) >= 0
    assert sha(SHARED / 'module100.fdc') == shared['constraint']['sha256']
    for source, digest in REPLACEMENTS.values():
        assert sha(source) == digest
    return front, shared


def prepare():
    audit_local()
    prior = read(PRIOR)
    assert prior['CPU74_nominal_function_pass'] and prior['nominal_cycle_gate_pass']
    assert sha(CURRENT / 'INPUT_MANIFEST.json') == prior['prepared_source_manifest_sha256']
    old = read(CURRENT / 'INPUT_MANIFEST.json')
    out = A / (datetime.now().strftime('%Y%m%d_%H%M%S') + '_COMPUTE_FRONTEND_FULL74_INPUT')
    out.mkdir()
    rows, changed = [], []
    for item in old['inputs']:
        row = dict(item)
        original = windows_path(row['path'])
        assert sha(original) == row['sha256']
        source = original
        if row['role'] == 'rtl' and original.name in REPLACEMENTS:
            source = REPLACEMENTS[original.name][0]
            changed.append(original.name)
        dest = out / row['role'] / original.name
        dest.parent.mkdir(exist_ok=True)
        assert not dest.exists()
        shutil.copyfile(long_path(source), long_path(dest))
        assert sha(dest) == sha(source)
        row.update(path=linux_path(dest), previous_sha256=row['sha256'], sha256=sha(dest), selected_from=str(source))
        rows.append(row)
    assert set(changed) == set(REPLACEMENTS)
    for source, name in [(Path(__file__), 'run_compute_frontend_full74.py'),
                         (FRONT / 'RESULT.json', 'frontend_production_screen.json'),
                         (FRONT / 'INPUT_MANIFEST.json', 'frontend_production_screen_manifest.json'),
                         (SHARED / 'MODULE_SYNTHESIS_RESULT.json', 'shared_bound_adaptive_screen.json')]:
        dest = out / 'provenance' / name
        assert not dest.exists()
        shutil.copyfile(source, dest)
        rows.append(dict(path=linux_path(dest), original=str(source), role='provenance', sha256=sha(dest)))
    batch = dict(schema='p125.immutable_full74_batch.v1', variant=VARIANT, simulation_profiles=['nominal'], inputs=rows,
        changed_from_prior=changed, baseline_input_manifest=str(CURRENT / 'INPUT_MANIFEST.json'),
        baseline_manifest_sha256=sha(CURRENT / 'INPUT_MANIFEST.json'), baseline_result=str(PRIOR), baseline_result_sha256=sha(PRIOR),
        local_screens=[str(FRONT / 'RESULT.json'), str(SHARED / 'MODULE_SYNTHESIS_RESULT.json')],
        scope='Promoted Compute + production-parameter-qualified Frontend on current Job/margin2/Chain/Prefix/Reader source set; unchanged Golden, firmware, DDR, exact INT32 and 1024-lane semantics.',
        authorization='User requested one full74 simulation before considering NPU top-level optimization.', goal_complete=False)
    save(out / 'INPUT_MANIFEST.json', batch)
    return out / 'INPUT_MANIFEST.json'


def review(manifest):
    audit_local()
    batch = read(manifest)
    candidates = [p for p in (ROOT / 'results').glob('*_graph74_' + VARIANT + '/RESULT.json')
                  if read(p).get('prepared_source_manifest_sha256') == sha(manifest)]
    assert len(candidates) == 1
    path = candidates[0]
    result = read(path)
    assert result['result'] == 'pass_nominal_only' and result['CPU74_nominal_function_pass'] and result['nominal_cycle_gate_pass']
    assert result['simulation_profiles'] == ['nominal'] and len(result['measurements']) == 1
    for run in result['runs']:
        assert run['exit_code'] == 0 and sha(path.parent / run['log']) == run['sha256']
    cmd = next(x['command'] for x in result['runs'] if x['stage'] == 'compile0')
    assert {x for x in cmd if Path(x).suffix in ('.sv', '.v')} == {row['path'] for row in batch['inputs'] if row['role'] == 'rtl'}
    old = {(x['role'], Path(x['path']).name): x['sha256'] for x in read(CURRENT / 'INPUT_MANIFEST.json')['inputs']}
    changed = []
    for row in batch['inputs']:
        source = windows_path(row['path'])
        assert sha(source) == row['sha256']
        if row['role'] == 'provenance':
            continue
        assert result['source_sha256'][row['path']] == row['sha256']
        if row['sha256'] != old[(row['role'], source.name)]:
            assert row['role'] == 'rtl'
            changed.append(source.name)
    assert set(changed) == set(REPLACEMENTS)
    for value, digest in result['source_sha256'].items():
        assert sha(long_path(path.parent / 'source' / windows_path(value).relative_to(ROOT))) == digest
    assert sha(path.parent / 'firmware.elf') == result['firmware_sha256']
    assert sha(path.parent / 'firmware.memh') == result['boot_sha256']
    assert sha(PRIOR) == batch['baseline_result_sha256']
    prior = read(PRIOR)
    assert result['independent_oracles'] == prior['independent_oracles']
    now, before = result['measurements'][0], prior['measurements'][0]
    assert now['operator_checkpoints'] == before['operator_checkpoints']
    fields = ['ops', 'conv', 'raw32', 'quant', 'activated', 'useful', 'peak', 'DDR_aw', 'DDR_b', 'DDR_ar', 'detections', 'verified_bytes', 'source_oracle_preloaded']
    assert all(now[k] == before[k] for k in fields)
    assert now['cycles'] <= before['cycles'] == 5329783
    review_result = dict(status='pass_exact_compute_frontend_combination_nominal',
        input_manifest=str(manifest), input_manifest_sha256=sha(manifest), full74=str(path), full74_sha256=sha(path),
        measurements={k: now[k] for k in ['cycles'] + fields}, cycle_delta=now['cycles'] - before['cycles'],
        changed_rtl=changed, all74_checkpoints_identical=True, independent_oracles_identical=True,
        local_screens=batch['local_screens'], source_files_sha256={Path(x['path']).name: x['sha256'] for x in batch['inputs'] if x['role'] == 'rtl'},
        stress='not_run', route='not_run', whole_NPU_timing_qualified=False,
        next='Refresh actual Fabric child qualification/bindings, then measure Fabric before complete CPU endpoint.')
    save(manifest.parent / 'REVIEW.json', review_result)
    save(manifest.parent / 'LIVE.json', dict(phase='complete', result=str(path), review=str(manifest.parent / 'REVIEW.json')))
    print('REVIEW', manifest.parent / 'REVIEW.json', flush=True)
    print(__import__('json').dumps(review_result['measurements']), flush=True)
    return review_result


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--review-manifest', type=Path)
    args = ap.parse_args()
    if args.review_manifest:
        review(args.review_manifest.resolve())
        return
    manifest = prepare()
    print('INPUT_MANIFEST', manifest, flush=True)
    try:
        with serial_lease(simulation=True):
            save(manifest.parent / 'LIVE.json', dict(phase='preflight'))
            pre = execute([sys.executable, ROOT / 'tools/check_p125_environment.py'], manifest.parent, manifest.parent / 'environment.json')
            save(manifest.parent / 'PREFLIGHT_RESULT.json', pre)
            assert pre['exit_code'] == 0 and read(manifest.parent / 'environment.json')['pass']
            cmd = ['wsl.exe', '-d', contract()['wsl_distribution'], '--', 'python3',
                   linux_path(ROOT / 'tools/run_graph74_nominal_bottom_up.py'), '--input-manifest', linux_path(manifest)]
            save(manifest.parent / 'LIVE.json', dict(phase='full74_compile_and_nominal', command=cmd))
            print('FULL74_START', flush=True)
            with (manifest.parent / 'launcher.log').open('w', encoding='utf-8') as log:
                rc = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, timeout=1800).returncode
            save(manifest.parent / 'LAUNCH_RESULT.json', dict(exit_code=rc, command=cmd, log='launcher.log', sha256=sha(manifest.parent / 'launcher.log')))
            assert rc == 0
        review(manifest)
    except Exception as exc:
        save(manifest.parent / 'FAILURE.json', dict(error=repr(exc)))
        raise


if __name__ == '__main__':
    main()
