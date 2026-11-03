"""Bind the selected NPU to frozen R11 and qualify normal physical execution."""
import argparse
from pathlib import Path
import re
import shutil
import traceback

import i10c_p178_submission_qualification as npu
import i10c_p97_l2_combination as retained
import i10c_p94_r10_physical as physical
from prepare_soc_path_repair import clone
from i10c_p50_combined_repairs import qualify_capacity_record
from v061_flow import timing

q, c, soc = retained.q, retained.c, retained.soc
PARENT = retained.BUILD
LABEL = 'I10C_SOC_SELECTED_R12'
BUILD = soc.BUILD_ROOT / LABEL
OUT = soc.OUT / 'P179_SUBMISSION_SYSTEM_R1'
RECORD = soc.OUT / LABEL
ROUTE = OUT / 'normal16'


def record(path):
    return dict(path=str(path), sha256=q.sha(path))


def prepare():
    manifest = npu.verify()
    soc.verify_files(PARENT)
    assert not OUT.exists() and not BUILD.exists() and not RECORD.exists()
    OUT.mkdir()
    _, created = clone(PARENT.name, LABEL)
    assert created == BUILD
    (BUILD / 'map_link.tcl').unlink()
    compiled = retained.assembly.production.compiled(BUILD)
    flow = (BUILD / 'run.tcl').read_text()
    binding, changes = {}, []
    for row in manifest['inputs']:
        if row['role'] not in ['rtl', 'physical_clock_rtl']:
            continue
        source = q.windows_path(row['path'])
        matches = [p for p in compiled.values() if p.name == source.name]
        assert len(matches) <= 1, source
        if not matches and source.name != 'p107_linear_mirror.sv':
            continue
        target = matches[0] if matches else BUILD / 'snapshot/npu_c10' / source.name
        before = q.sha(target) if target.exists() else None
        shutil.copyfile(source, target)
        if not matches:
            flow = q.one(flow, 'set_option max_threads 4\n',
                'set_option max_threads 4\nadd_design {' + target.as_posix() + '} -library work\n')
        relative = target.relative_to(BUILD).as_posix()
        binding[relative] = row['sha256']
        if before != row['sha256']:
            changes.append(dict(path=relative, before=before, sha256=row['sha256']))
    (BUILD / 'run.tcl').write_text(flow, encoding='utf-8')
    for relative in ['silu.mem', 'rtl/post/cy_exp.mem', 'rtl/post/cy_sigmoid.mem']:
        source = npu.EP / relative
        assert q.sha(source) == q.sha(PARENT / relative)
        shutil.copyfile(source, BUILD / relative)
    for source in (PARENT / 'snapshot/source').rglob('*'):
        if source.is_file():
            assert q.sha(source) == q.sha(BUILD / source.relative_to(PARENT)), source
    for source in PARENT.rglob('*.fdc'):
        assert q.sha(source) == q.sha(BUILD / source.relative_to(PARENT)), source
    shutil.copyfile(__file__, BUILD / 'submission_launcher.py')
    soc.save_manifest(BUILD, parent=str(PARENT), parent_manifest_sha256=q.sha(PARENT / 'INPUT_MANIFEST.json'),
        NPU_endpoint_manifest_sha256=q.sha(npu.EP / 'INPUT_MANIFEST.json'),
        simulation_manifest_sha256=q.sha(npu.SIM / 'INPUT_MANIFEST.json'), source_binding=binding,
        changes=changes, CPU_core_changed=False, CPU_wrapper_changed=False, constraints_changed=False,
        compiled_production_sources={r:q.sha(p) for r,p in retained.assembly.production.compiled(BUILD).items()})
    RECORD.mkdir()
    q.save(OUT / 'PREPARED.json', dict(timestamp=q.now(), build=str(BUILD), changes=changes,
        source_manifest_sha256=q.sha(BUILD / 'INPUT_MANIFEST.json'), authorization=record(npu.OUT / 'AUTHORIZATION.json')))
    verify()
    print(dict(prepared=LABEL, changed_files=len(changes), source_bound_files=len(binding)), flush=True)


def verify():
    npu.verify()
    soc.verify_files(PARENT)
    manifest = soc.verify_files(BUILD)
    assert manifest['NPU_endpoint_manifest_sha256'] == q.sha(npu.EP / 'INPUT_MANIFEST.json')
    assert manifest['simulation_manifest_sha256'] == q.sha(npu.SIM / 'INPUT_MANIFEST.json')
    for relative, digest in manifest['source_binding'].items():
        assert q.sha(BUILD / relative) == digest
    for source in (PARENT / 'snapshot/source').rglob('*'):
        if source.is_file():
            assert q.sha(source) == q.sha(BUILD / source.relative_to(PARENT)), source
    for source in PARENT.rglob('*.fdc'):
        assert q.sha(source) == q.sha(BUILD / source.relative_to(PARENT)), source
    return manifest


def npu_gates():
    npu.verify()
    result = q.read(npu.OUT / 'ENDPOINT_RESULT.json')
    assert result['input_manifest_sha256'] == q.sha(npu.EP / 'INPUT_MANIFEST.json')
    assert result['snr_sha256'] == q.sha(Path(result['snr']))
    for check in ['setup', 'hold']:
        rows = result['metrics'][check]
        assert rows and all(r['wns_ns'] >= 0 and r['failing_endpoints'] == 0 for r in rows), rows
    cap = result['capacity']
    assert cap['array_dual_INT8_APM'] == 512 and cap['structural_INT8_lanes'] == 1024
    full = q.read(npu.OUT / 'FULL74_REVIEW.json')
    assert full['function_pass'] and full['performance_pass']
    assert full['source_manifest']['sha256'] == q.sha(npu.SIM / 'INPUT_MANIFEST.json')
    assert full['result']['sha256'] == q.sha(Path(full['result']['path']))
    return dict(endpoint=record(npu.OUT / 'ENDPOINT_RESULT.json'), full74=record(npu.OUT / 'FULL74_REVIEW.json'))


def cpu_binding():
    original = soc.OUT / 'P98_R11_QUALIFICATION_R2/coremark'
    evidence = {}
    sources = []
    for label in ['control', 'selected']:
        directory = original / label
        manifest = soc.verify_files(directory)
        result = q.read(directory / 'RESULT.json')
        assert result['passed'] and result['source_manifest_sha256'] == q.sha(directory / 'INPUT_MANIFEST.json')
        assert len(result['runs']) == 2
        for row in result['runs']:
            assert row['passed'] and row['log_sha256'] == q.sha(directory / row['mode'] / 'vsim.log')
            if label == 'selected':
                assert row['performance_nonregression'] and row['retirement_match']
        if label == 'selected':
            for row in manifest['sources']:
                source = Path(row['path'])
                assert q.sha(source) == row['sha256']
                if source.is_relative_to(PARENT):
                    current = BUILD / source.relative_to(PARENT)
                    assert q.sha(current) == row['sha256']
                    sources.append(dict(path=str(current), sha256=row['sha256']))
        evidence[label] = record(directory / 'RESULT.json')
    assert sources
    return dict(timestamp=q.now(), passed=True, rerun=False,
        reason='Every production CPU/support source and the complete snapshot/source tree are byte-identical to qualified R11.',
        system_manifest_sha256=q.sha(BUILD / 'INPUT_MANIFEST.json'), sources=sources, evidence=evidence,
        limitation='Reused local CPU/Boot/L2 CoreMark regression, not a new physical or board qualification.')


def synth():
    verify()
    gates = npu_gates()
    assert not (RECORD / 'PROCESS.json').exists()
    npu.live('P179_R12_system_synthesis', True, selected_system_build=str(BUILD))
    try:
        retained.assembly.boot.affinity()
        with c.serial_lease():
            process = c.run([c.contract()['required_tools']['pds_shell'], '-file', BUILD / 'run.tcl'],
                BUILD, RECORD / 'pds.log', timeout=7200)
        q.save(RECORD / 'PROCESS.json', process)
        soc.collect(LABEL)
        result = qualify_capacity_record(RECORD / 'RESULT.json')
        parsed = result['timing']
        setup = [r for r in parsed['timing_rows'] if r['section'].startswith('Setup Summary')]
        review = dict(timestamp=q.now(), source_manifest_sha256=q.sha(BUILD / 'INPUT_MANIFEST.json'),
            result=record(RECORD / 'RESULT.json'), gates=gates, metrics=result['metrics'],
            all_setup_nonnegative=bool(setup) and all(r['wns_ns'] >= 0 and not r['failing'] for r in setup),
            negative_rows=result['negative_rows'], physical=False, timing_closed=False)
        q.save(OUT / 'SYSTEM_REVIEW.json', review)
        q.save(OUT / 'CPU_SUPPORT_BINDING.json', cpu_binding())
        verify()
        print(dict(metrics=result['metrics'], all_setup_nonnegative=review['all_setup_nonnegative'],
            negative_rows=review['negative_rows']), flush=True)
    finally:
        npu.live('P179_R12_system_synthesis_terminal')


def prerequisites():
    verify()
    gates = npu_gates()
    review = q.read(OUT / 'SYSTEM_REVIEW.json')
    assert review['source_manifest_sha256'] == q.sha(BUILD / 'INPUT_MANIFEST.json')
    assert review['result']['sha256'] == q.sha(RECORD / 'RESULT.json')
    assert review['all_setup_nonnegative'], review['negative_rows']
    unexpected = [r for r in review['negative_rows'] if not (
        r['section'].startswith('Hold Summary') and r['clocks'] in [
            ['ddrphy_sysclk', 'ddrphy_sysclk'], ['ddrphy_sysclk', 'phy_dq_sysclk_1']]
        or r['section'].startswith('Skew Summary') and r['clocks'] in [
            ['phy_dq_clk_0', 'phy_dq_sysclk_0'], ['phy_dq_clk_1', 'phy_dq_sysclk_1']])]
    assert not unexpected, unexpected
    baseline = q.read(soc.OUT / PARENT.name / 'RESULT.json')['metrics']
    for resource in ['bram36eq', 'apm']:
        assert review['metrics'][resource] <= baseline[resource]
    binding = cpu_binding()
    prior = q.read(OUT / 'CPU_SUPPORT_BINDING.json')
    for key in ['system_manifest_sha256', 'sources', 'evidence']:
        assert prior[key] == binding[key]
    snr = Path(q.read(RECORD / 'RESULT.json')['snr'])
    netlist = snr.with_name(soc.TOP + '_syn.vm')
    result = q.read(RECORD / 'RESULT.json')
    assert result['snr_sha256'] == q.sha(snr) and result['netlist_sha256'] == q.sha(netlist)
    return dict(system_manifest_sha256=q.sha(BUILD / 'INPUT_MANIFEST.json'), NPU=gates,
        synthesis_result=record(RECORD / 'RESULT.json'), CPU_support=record(OUT / 'CPU_SUPPORT_BINDING.json'),
        historical_DDR_PHY_synthesis_negatives=review['negative_rows'],
        synthesis_negatives_must_close_after_route=True, syn_netlist=record(netlist))


def configure_physical():
    physical.BUILD, physical.OUT = BUILD, ROUTE
    physical.prerequisites = prerequisites
    physical.verify = verify_route


def route_prepare():
    gates = prerequisites()
    assert not ROUTE.exists()
    ROUTE.mkdir()
    text = physical.TEMPLATE.read_text().replace(physical.TEMPLATE.parent.as_posix(), BUILD.as_posix())
    for token in ['set_option max_threads 16', 'mode normal ', 'route_mode normal ',
                  'fix_hold_violation_in_route TRUE', 'report_exception true', 'generate_bitstream false']:
        assert token in text, token
    assert 'mode fast' not in text and not re.search(r'launch_tasks.*(?:syn_1|generate_bitstream)', text)
    (ROUTE / 'route.tcl').write_text(text, encoding='ascii')
    shutil.copyfile(__file__, ROUTE / 'launcher.py')
    q.save(ROUTE / 'INPUT_MANIFEST.json', dict(timestamp=q.now(), build=str(BUILD), gates=gates,
        files={p.name:q.sha(p) for p in ROUTE.iterdir() if p.is_file()}, mode='normal', threads_max=16,
        CPU200_paused=True, board=False, timing_checks_waived=False))
    verify_route()
    print(dict(prepared=str(ROUTE), mode='normal', threads=16), flush=True)


def verify_route():
    manifest = soc.verify_files(ROUTE)
    assert manifest['gates'] == prerequisites()
    assert q.sha(Path(__file__)) == manifest['files']['launcher.py']
    return manifest


def route_run():
    configure_physical()
    verify_route()
    npu.live('P179_R12_normal16_physical', True, selected_system_build=str(BUILD),
        selected_physical_evidence=str(ROUTE), physical_started=True)
    try:
        physical.run()
    finally:
        npu.live('P179_R12_physical_terminal')


def route_collect():
    configure_physical()
    physical.collect()


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare', 'verify', 'synth', 'route_prepare', 'route_run', 'route_collect'])
    action = parser.parse_args().action
    try:
        globals()[action]()
    except Exception:
        OUT.mkdir(exist_ok=True)
        q.save(OUT / (action + '_FAILURE.json'), dict(timestamp=q.now(), traceback=traceback.format_exc()))
        raise
