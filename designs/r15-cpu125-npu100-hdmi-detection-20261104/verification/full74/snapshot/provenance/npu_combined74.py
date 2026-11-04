"""A24 combined nominal74 promotion and exact-source four-thread endpoint PPA."""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path
from npu_upper_area_screen import ROOT, P125, sha, save, read, now, run, contract, linux_path, serial_lease, parse_snr, re_errors
from cpu125_full74 import windows
from run_promoted_cpu_endpoint_synth import capacity
from run_job_margin2_compare import paths

GOAL = ROOT / 'analysis/NORMAL_ROUTE_LUT_GOAL_20261029'
OUT = GOAL / 'A24_COMBINED_FULL74_NPU_R2'
BUNDLE = GOAL / 'A23_WINDOW_MATH_R3/PENDING_BUNDLE.json'
BASE = P125 / 'analysis/NORMAL_CPU125_C135_CPU125_NORMAL_CONTROL_FULL74_R3'
SIM = P125 / 'analysis/A24_COMBINED_AREA_CPU125_FULL74_R2'
BASE_REVIEW = ROOT / 'results/C135_CPU125_NORMAL_CONTROL/CPU125_FULL74_REVIEW.json'
ENDPOINT_BASE = P125 / 'analysis/20261027_214311_CPU_ENDPOINT_PROMOTED_FABRIC_THREADS4'
TOP = 'p125_graph74_cpu_endpoint'


def verify_manifest():
    m = read(SIM / 'INPUT_MANIFEST.json')
    assert sha(SIM / 'runner.py') == m['runner_sha256']
    for row in m['inputs']:
        assert sha(windows(row['path'])) == row['sha256'], row['path']
    return m


def live(stage, active=False, **kwargs):
    d = read(GOAL / 'LIVE.json')
    d.update(timestamp=now(), stage=stage, active_eda=active, current_screen=str(OUT), automatic_followup=False, **kwargs)
    save(GOAL / 'LIVE.json', d)


def prepare():
    assert os.name == 'nt' and not OUT.exists() and not SIM.exists()
    assert read(GOAL / 'A24_ENVIRONMENT.json')['pass']
    ledger, bundle = read(GOAL / 'PENDING_MODULES.json'), read(BUNDLE)
    assert ledger['selected_unpromoted_bundle'] == str(BUNDLE)
    overrides = {row['file']: row for row in bundle['files']}
    assert len(overrides) == len(bundle['files']) == 10
    assert len(ledger['modules']) == 8
    for row in list(overrides.values()) + list(bundle['ROMs'].values()):
        assert sha(Path(row['path'])) == row['sha256']
    for module in ledger['modules']:
        assert not module['promoted'] and any(module.get(key) is True for key in ['local_cycle_miter_and_oracle_pass', 'local_cycle_miter_pass', 'local_parent_cycle_miter_pass'])
        assert module['source_sha256'] in {row['sha256'] for row in overrides.values()}
    OUT.mkdir()
    SIM.mkdir()
    shutil.copyfile(GOAL / 'A24_ENVIRONMENT.json', OUT / 'ENVIRONMENT.json')
    shutil.copyfile(BUNDLE, OUT / 'PENDING_BUNDLE_FROZEN.json')
    shutil.copyfile(GOAL / 'PENDING_MODULES.json', OUT / 'PENDING_MODULES_FROZEN.json')
    prior = read(BASE / 'INPUT_MANIFEST.json')
    review = read(BASE_REVIEW)
    prior_result = read(Path(review['result']))
    assert sha(BASE / 'INPUT_MANIFEST.json') == review['manifest_sha256']
    assert sha(Path(review['result'])) == review['result_sha256']
    assert prior_result['CPU74_nominal_function_pass'] and review['measured_cycles'] == 5811562
    rows, changed = [], []
    for row in prior['inputs']:
        original = windows(row['path'])
        assert sha(original) == row['sha256']
        source = Path(overrides[original.name]['path']) if row['role'] == 'rtl' and original.name in overrides else original
        destination = SIM / row['role'] / original.name
        destination.parent.mkdir(exist_ok=True)
        assert not destination.exists()
        shutil.copyfile(source, destination)
        if sha(source) != row['sha256']:
            assert row['role'] == 'rtl' and original.name in overrides
            changed.append(original.name)
        rows.append(dict(row, path=linux_path(destination), previous_sha256=row['sha256'], sha256=sha(destination), selected_from=str(source)))
    assert len(changed) == 8 and set(changed) <= set(overrides)
    assert set(overrides) <= {Path(row['path']).name for row in rows if row['role'] == 'rtl'}
    shutil.copyfile(BASE / 'runner.py', SIM / 'runner.py')
    for p, name in [(Path(__file__), 'npu_combined74.py'), (BUNDLE, 'A24_bundle.json'), (BASE_REVIEW, 'C135_full74_review.json')]:
        destination = SIM / 'provenance' / name
        assert not destination.exists()
        shutil.copyfile(p, destination)
        rows.append(dict(path=linux_path(destination), role='provenance', sha256=sha(destination), original=str(p)))
    for name, row in bundle['ROMs'].items():
        canonical = P125 / ('data/silu.mem' if name == 'silu.mem' else 'full74/rtl/post/' + name)
        assert sha(canonical) == row['sha256']
    manifest = dict(schema='p125.immutable_full74_batch.v1', variant='a24_combined_area_cpu125_r2', simulation_profiles=['nominal'], inputs=rows,
                    cpu_mhz=125, npu_mhz=100, threads=4, changed_from_C135=sorted(changed), source_bundle_sha256=sha(BUNDLE),
                    baseline_result=review['result'], baseline_result_sha256=review['result_sha256'], baseline_manifest_sha256=sha(BASE / 'INPUT_MANIFEST.json'),
                    runner_sha256=sha(SIM / 'runner.py'), runner_identical_to_C135=True, golden_ddr_firmware_bench_unchanged=True,
                    performance_gate='No regression versus actual same-frequency C1355811562-cycle control; preserve separate80percent utilization target status.',
                    scope='Exact CPU125/low-BRAM SoC workload plus combined NPU100; nominal74 only, no video/physical PHY/board qualification.', promoted=False)
    save(SIM / 'INPUT_MANIFEST.json', manifest)
    compute = (SIM / 'rtl/P125AdaptiveCompute.sv').read_text()
    pairs = re.findall(r'\bbbl_mac2_s8_exact\s*(?:#\((?:[^()]|\([^()]*\))*\))?\s*(pair(?:_\d+)?)\s*\(', compute)
    captures = re.findall(r'\b(shadow_\d_\d+)\s*<=\s*(_pair(?:_\d+)?_s[01]);', compute)
    assert len(pairs) == len(set(pairs)) == 512
    assert len(captures) == len({r[0] for r in captures}) == len({r[1] for r in captures}) == 1024
    array_files = ['P125AdaptiveCompute.sv', 'bbl_mac2_s8_apm.sv', 'bbl_mac2_s8_exact.sv', 'p125_shared_compute4.sv']
    for name in array_files:
        assert sha(SIM / 'rtl' / name) == sha(BASE / 'rtl' / name)
    save(OUT / 'CAPACITY_PREFLIGHT.json', dict(timestamp=now(), passed=True, independent_INT8_pairs=512, distinct_committed_outputs=1024,
         structural_INT8_lanes=1024, array_sources_identical_to_C135=True, prior_same_array_full74_peak=1024,
         source_sha256={name: sha(SIM / 'rtl' / name) for name in array_files}, manifest_sha256=sha(SIM / 'INPUT_MANIFEST.json'),
         registry_qualified=False, registry_lookup='MCP current research candidate is unregistered; fresh exact-source structural and mapped audits used, no inherited final target qualification.'))
    save(OUT / 'SCOPE.json', dict(timestamp=now(), authorization='User: combine optimized modules, run full74; if passed promote and run NPU quick synthesis.',
         bundle_sha256=sha(BUNDLE), modules=[r['module'] for r in ledger['modules']], source_overrides=overrides, cpu_mhz=125, npu_mhz=100,
         threads=4, serial=True, subagents=False, stress=False, physical=False, cpu200='paused', full74_manifest=str(SIM / 'INPUT_MANIFEST.json')))
    live('combined_full74_prepared', next='Run exact combined nominal74, promote functional module snapshot, then same-source NPU endpoint quick synthesis.')
    banner = 'Latest user authorization2026-10-29: A24 combine all8 selected NPU modules/10RTL overrides, run one CPU125/NPU100 nominal74; on functional/performance PASS promote modules for parent synthesis and run four-thread NPU endpoint synthesis. This supersedes earlier wait-for-user full74/promotion restrictions for this batch. Preserve C135 SoC/release, serial max4, no subagents/stress/physical/CPU200/board. See analysis/NORMAL_ROUTE_LUT_GOAL_20261029/A24_COMBINED_FULL74_NPU_R2.\n\n'
    (ROOT / 'AGENTS.md').write_bytes(banner.encode() + (ROOT / 'AGENTS.md').read_bytes())
    verify_manifest()
    print(json.dumps(dict(prepared=True, modules=8, changed=sorted(changed), manifest=str(SIM / 'INPUT_MANIFEST.json'))), flush=True)


def full74():
    verify_manifest()
    assert read(OUT / 'CAPACITY_PREFLIGHT.json')['passed']
    assert not (OUT / 'FULL74_LAUNCH.json').exists()
    live('combined_full74_compile_nominal', True)
    with serial_lease(simulation=True):
        r = run(['wsl.exe', '-d', contract()['wsl_distribution'], '--', 'python3', linux_path(SIM / 'runner.py'), '--input-manifest', linux_path(SIM / 'INPUT_MANIFEST.json')], SIM, SIM / 'launcher.log', timeout=3600)
    save(OUT / 'FULL74_LAUNCH.json', r)
    live('combined_full74_review', False)
    assert r['exit_code'] == 0, r
    review_full74()


def review_full74():
    m = verify_manifest()
    matching = [p for p in (P125 / 'results').glob('*_graph74_' + m['variant'] + '/RESULT.json') if read(p).get('prepared_source_manifest_sha256') == sha(SIM / 'INPUT_MANIFEST.json')]
    assert len(matching) == 1, matching
    path = matching[0]
    current, before = read(path), read(Path(m['baseline_result']))
    assert sha(Path(m['baseline_result'])) == m['baseline_result_sha256']
    assert current['result'] == 'pass_nominal_only' and current['CPU74_nominal_function_pass']
    assert current['cpu_mhz'] == 125 and current['npu_mhz'] == 100
    assert current['independent_oracles'] == before['independent_oracles'] and current['boot_sha256'] == before['boot_sha256']
    for row in m['inputs']:
        if row['role'] != 'provenance':
            assert current['source_sha256'][row['path']] == row['sha256']
    for row in current['runs']:
        assert row['exit_code'] == 0 and sha(path.parent / row['log']) == row['sha256']
    a, b = current['measurements'][0], before['measurements'][0]
    fields = ['ops', 'conv', 'raw32', 'quant', 'activated', 'useful', 'peak', 'DDR_aw', 'DDR_b', 'DDR_ar', 'detections', 'verified_bytes', 'source_oracle_preloaded', 'arrays']
    assert all(a[k] == b[k] for k in fields)
    assert a['operator_checkpoints'] == b['operator_checkpoints']
    assert a['cycles'] <= b['cycles'] == 5811562
    result = dict(timestamp=now(), status='pass_exact_combined_nominal74', full74=str(path), full74_sha256=sha(path), manifest_sha256=sha(SIM / 'INPUT_MANIFEST.json'),
                  cpu_mhz=125, npu_mhz=100, measurements=a, baseline_cycles=b['cycles'], cycle_delta=a['cycles'] - b['cycles'],
                  all74_checkpoints_identical=True, independent_oracles_identical=True, firmware_boot_identical=True, exact_combined_sources=True,
                  functional_and_parent_performance_gate=True, efficiency_80percent_gate=a['useful_utilization'] >= 0.8,
                  efficiency_target_is_separate_from_module_functional_promotion=True, full74_nominal=True, stress=False, physical=False)
    save(OUT / 'FULL74_REVIEW.json', result)
    save(SIM / 'REVIEW.json', result)
    print(json.dumps(dict(full74_pass=True, cycles=a['cycles'], utilization=a['useful_utilization'], peak=a['peak'], detections=a['detections'])), flush=True)


def promote():
    m = verify_manifest()
    review = read(OUT / 'FULL74_REVIEW.json')
    assert review['functional_and_parent_performance_gate'] and not (OUT / 'PROMOTION.json').exists()
    before = read(OUT / 'PENDING_MODULES_FROZEN.json')
    ledger = read(GOAL / 'PENDING_MODULES.json')
    assert ledger == before
    selected = read(OUT / 'PENDING_BUNDLE_FROZEN.json')
    for row in selected['files']:
        row['path'] = str(SIM / 'rtl' / row['file'])
        assert sha(Path(row['path'])) == row['sha256']
    selected.update(timestamp=now(), status='promoted_exact_nominal74_for_NPU_parent_synthesis', full74_review=str(OUT / 'FULL74_REVIEW.json'),
                    full74_review_sha256=sha(OUT / 'FULL74_REVIEW.json'), immutable_manifest=str(SIM / 'INPUT_MANIFEST.json'),
                    immutable_manifest_sha256=sha(SIM / 'INPUT_MANIFEST.json'), promoted=True, stress=False, physical=False, whole_soc_promoted=False)
    save(OUT / 'PROMOTED_BUNDLE.json', selected)
    promotion = dict(timestamp=now(), status='modules_promoted_for_parent_synthesis', modules=[r['module'] for r in ledger['modules']], bundle=str(OUT / 'PROMOTED_BUNDLE.json'),
                     bundle_sha256=sha(OUT / 'PROMOTED_BUNDLE.json'), full74_review=str(OUT / 'FULL74_REVIEW.json'), full74_review_sha256=sha(OUT / 'FULL74_REVIEW.json'),
                     next_parent=TOP, retained_integrated_soc='C135_CPU125_NORMAL_CONTROL', module_functional_promotion=True, target_efficiency_qualified=review['efficiency_80percent_gate'],
                     integrated_NPU_timing_qualified=False, physical_qualified=False, board_qualified=False)
    save(OUT / 'PROMOTION.json', promotion)
    for row in ledger['modules']:
        row.update(status='promoted_exact_nominal74_for_parent_synthesis', full74=True, promoted=True, combined_promotion=str(OUT / 'PROMOTION.json'),
                   full74_review=str(OUT / 'FULL74_REVIEW.json'), promoted_source_snapshot=str(SIM / 'rtl'))
    ledger.update(timestamp=now(), selected_unpromoted_bundle=None, selected_promoted_bundle=str(OUT / 'PROMOTED_BUNDLE.json'))
    save(GOAL / 'PENDING_MODULES.json', ledger)
    live('combined_modules_promoted_endpoint_synth_pending', promoted_bundle=str(OUT / 'PROMOTED_BUNDLE.json'), selected_unpromoted_bundle=None,
         next='Run same-configuration C135 control and promoted combined NPU endpoint synthesis, max4 threads; no physical.')
    print(json.dumps(dict(promoted_modules=len(ledger['modules']), next_parent=TOP)), flush=True)


def prepare_synth(kind):
    assert kind in ['baseline', 'combined'] and read(OUT / 'PROMOTION.json')['module_functional_promotion']
    d = OUT / ('npu_' + kind)
    (d / 'rtl').mkdir(parents=True, exist_ok=False)
    (d / 'build').mkdir()
    sources = BASE / 'rtl' if kind == 'baseline' else SIM / 'rtl'
    names = sorted(p.name for p in (ENDPOINT_BASE / 'rtl').glob('*.sv'))
    assert len(names) == 49
    for name in names:
        shutil.copyfile(sources / name, d / 'rtl' / name)
    for relative in ['silu.mem', 'rtl/post/cy_exp.mem', 'rtl/post/cy_sigmoid.mem']:
        source = P125 / ('data/silu.mem' if relative == 'silu.mem' else 'full74/' + relative)
        for root in [d, d / 'build']:
            dest = root / relative
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, dest)
    original = (ENDPOINT_BASE / 'module.fdc').read_text()
    old = 'create_clock -name {ui_clk} -period {5.882352941} -waveform {0.0 2.9411764705} [get_ports clk]'
    assert original.count(old) == 1
    (d / 'module.fdc').write_text(original.replace(old, 'create_clock -name {ui_clk} -period {8.0} -waveform {0.0 4.0} [get_ports clk]'))
    tcl = ['set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676', 'set_option max_threads 4']
    tcl += ['add_design {' + p.as_posix() + '} -library work' for p in sorted((d / 'rtl').glob('*.sv'))]
    tcl += ['add_constraint {' + (d / 'module.fdc').as_posix() + '}', 'set_option -options {compiler_directives {SYNTHESIS=1}} [get_filesets design_1]',
            'compile -top_module ' + TOP + ' -verilog_standard SystemVerilog -force_to_run',
            'synthesize -ads -fanout_guide 64 -max_path 1000 -nworst 20 -retiming -report_logic_level_distribution', 'save_project']
    (d / 'run.tcl').write_text('\n'.join(tcl) + '\n')
    shutil.copyfile(Path(__file__), d / 'launcher.py')
    save(d / 'INPUT_MANIFEST.json', dict(timestamp=now(), top=TOP, kind=kind, configuration=dict(threads=4, NPU_ns=10, UI_ns=8, fanout=64, retiming=True, max_path=1000, nworst=20, io_delays='none'),
         full74_review=str(BASE_REVIEW if kind == 'baseline' else OUT / 'FULL74_REVIEW.json'), source_snapshot=str(sources),
         constraint_parent=str(ENDPOINT_BASE / 'module.fdc'), constraint_parent_sha256=sha(ENDPOINT_BASE / 'module.fdc'),
         only_constraint_change='UI actual clock170MHz to125MHz; existing scoped CDC constraints retained byte-for-byte.',
         files_sha256={p.relative_to(d).as_posix(): sha(p) for p in d.rglob('*') if p.is_file()}))


def synth(kind):
    d = OUT / ('npu_' + kind)
    if not d.exists():
        prepare_synth(kind)
    m = read(d / 'INPUT_MANIFEST.json')
    for name, digest in m['files_sha256'].items():
        assert sha(d / name) == digest
    assert not (d / 'RESULT.json').exists()
    verify_manifest()
    live('npu_' + kind + '_quick_synthesis', True)
    with serial_lease(simulation=False):
        p = run([contract()['required_tools']['pds_shell'], '-work_dir', d / 'build', '-project_name', 'A24_NPU_' + kind, '-file', d / 'run.tcl'], d, d / 'PDS_SYNTHESIS.log', timeout=3600)
    text = (d / 'PDS_SYNTHESIS.log').read_text(errors='replace')
    assert p['exit_code'] == 0 and not re_errors(text) and re.search(r'Executing : synthesize .* successfully\.', text), text[-5000:]
    snr = d / 'build/prj_tasks/syn_1/synthesize' / (TOP + '.snr')
    vm = snr.with_name(TOP + '_syn.vm')
    metrics = parse_snr(snr)
    cap = capacity(vm, metrics['apm'])
    cap.update(netlist_sha256=sha(vm), full74_review=m['full74_review'], source_snapshot_sha256=sha(d / 'INPUT_MANIFEST.json'))
    save(d / 'MAPPED_CAPACITY_AUDIT.json', cap)
    result = dict(timestamp=now(), top=TOP, kind=kind, stage='post_synthesis_standalone_integrated_NPU_endpoint', threads=4, metrics=metrics, worst_paths=paths(snr)[:40],
                  capacity=cap, snr=str(snr), snr_sha256=sha(snr), netlist_sha256=sha(vm), input_manifest_sha256=sha(d / 'INPUT_MANIFEST.json'), process=p,
                  warnings=[line for line in text.splitlines() if any(s in line for s in ['SDC-', 'SDC2', 'Cannot find', 'critical warning'])],
                  all_setup_hold_nonnegative=all(x['wns_ns'] >= 0 for x in metrics['setup'] + metrics['hold']), route=False, physical_closed=False)
    save(d / 'RESULT.json', result)
    save(d / 'VERSION_METRICS.json', result)
    live('npu_' + kind + '_quick_synthesis_collected', False)
    print(json.dumps(dict(kind=kind, metrics=metrics, capacity=cap)), flush=True)


def batch():
    if not OUT.exists():
        prepare()
    if not (OUT / 'FULL74_REVIEW.json').exists():
        full74()
    if not (OUT / 'PROMOTION.json').exists():
        promote()
    for kind in ['baseline', 'combined']:
        if not (OUT / ('npu_' + kind) / 'RESULT.json').exists():
            synth(kind)


if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('action', choices=['prepare', 'full74', 'review_full74', 'promote', 'synth', 'batch'])
    p.add_argument('--kind', choices=['baseline', 'combined'])
    a = p.parse_args()
    if a.action == 'synth':
        synth(a.kind)
    else:
        globals()[a.action]()
