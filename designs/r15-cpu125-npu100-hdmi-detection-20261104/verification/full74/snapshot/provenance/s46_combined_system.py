"""Freeze selected T04/T07-T10 candidates and qualify their actual combination."""
import argparse
import json
import os
import shutil
import sys
from pathlib import Path

import dma_qos_optimize as q
import s46_timing_candidates as c
import s46_timing_finish as full
import s46_seq_post_timing as seq

OUT = q.ROUND / 'T11_COMBINED_SYSTEM_R1'
SIM = q.P125 / 'analysis/RESOURCE_T11_COMBINED_SYSTEM_R1'
BUILD = Path('D:/PDS_builds/V061_20261028/T11_COMBINED_SYSTEM_R1')
PARENT = q.P125 / 'analysis/RESOURCE_T01_S46_TIMING_R1'
LOCAL = Path('D:/PDS_builds/V061_20261028')
SOC_PARENT = LOCAL / 'R12_S21_FINAL_NPU'
BASE_CYCLES = 6123492


def verify_manifest(directory):
    manifest = directory / 'INPUT_MANIFEST.json'
    m = q.read(manifest)
    for rel, expected in m['files'].items():
        assert q.sha(directory / rel) == expected, (directory, rel)
    return m


def selected_sources():
    stages = {
        'T04_S46_SEQ_POST_REFINE_R1': LOCAL / 'T04_S46_SEQ_POST_REFINE_R1/context/bank_compare',
        'T07_S46_READER_MARGIN_R1': LOCAL / 'T07_S46_READER_MARGIN_R1/reader/pairwise_state',
        'T08_S46_DMA_MARGIN_R1': LOCAL / 'T08_S46_DMA_MARGIN_R1/dma/cursor_mask',
        'T09_S46_WRITEBACK_REFINE_R1': LOCAL / 'T09_S46_WRITEBACK_REFINE_R1/capture_factored_r2',
        'T10_S46_WINDOW_REFINE_R1': LOCAL / 'T10_S46_WINDOW_REFINE_R1/column_shared+address_origin',
    }
    rows = []
    replacements = {}
    names = {
        'T04': ['p125_graph74_microprogram.sv', 'bbl_npu_yolo_post_candidate.sv'],
        'T07': ['p125_unified_tagged_read_engine.sv'],
        'T08': ['DMA4DDR_ctrl_v1.sv'],
        'T09': ['p125_mirror_writeback.sv'],
        'T10': ['p125_graph74_ddr_view4.sv'],
    }
    for stage, directory in stages.items():
        m = verify_manifest(directory)
        final = q.ROUND / stage / 'FINAL_VERIFICATION.json'
        assert q.read(final)['passed'], final
        result = directory / 'RESULT.json'
        assert result.exists()
        for name in names[stage[:3]]:
            replacements[name] = directory / 'rtl' / name
        rows.append(dict(stage=stage, directory=str(directory),
                         manifest_sha256=q.sha(directory / 'INPUT_MANIFEST.json'),
                         verification=str(final), verification_sha256=q.sha(final),
                         result=str(result), result_sha256=q.sha(result)))
    if OUT.name.endswith(('R3', 'R4', 'R5')):
        m = verify_manifest(SOC_PARENT)
        support = ['cpu/l2/l2_cache_core.v', 'cpu/l2/l2_line_axi_bridge.v',
                   'soc/soc_boot_sram.v', 'ddr/dma_stream_packer.v', 'ddr/WFIFOdma_v1.v']
        for rel in support:
            source = SOC_PARENT / 'snapshot/source' / rel
            replacements[source.name] = source
        rows.append(dict(stage='S36_selected_low_BRAM_SOC_supports',
                         manifest_sha256=q.sha(SOC_PARENT / 'INPUT_MANIFEST.json'),
                         sources={Path(rel).name: m['files']['snapshot/source/' + rel] for rel in support}))
    return replacements, rows


def endpoint_adapter(text):
    text = seq.changes(seq.ENDPOINT, text, 'raw_cfg')
    text = q.one(text, 'wire[31:0]post_cfg_data=seq_busy?seq_post_cfg_data:h_wr_data;',
                 'wire[31:0]post_cfg_wdata=seq_busy?seq_post_cfg_data:h_wr_data;')
    text = q.one(text, '.cfg_data_i(post_cfg_data),', '.cfg_data_i(post_cfg_wdata),')
    text = q.one(text, ' wire seq_post_cfg_wr;', ' wire seq_post_start;\n wire seq_post_cfg_wr;')
    text = q.one(text, '  .post_cfg_wr_o(seq_post_cfg_wr),',
                 '  .post_start_o(seq_post_start),.post_cfg_wr_o(seq_post_cfg_wr),')
    return q.one(text, ".cmd_valid_i(n_wr_en&&n_wr_addr==12'h600&&n_wr_data[0]),",
                 ".cmd_valid_i(seq_post_start||(h_wr_en&&!seq_busy&&h_wr_addr==12'h600&&h_wr_data[0])),")


def prepare():
    assert os.name == 'nt' and not OUT.exists() and not SIM.exists()
    replacements, evidence = selected_sources()
    OUT.mkdir()
    SIM.mkdir()
    q.save(OUT / 'AUTHORIZATION.json', dict(timestamp=q.now(),
        user_request='Combine the recently selected modules, run whole-system quick synthesis and full74, then promote if qualified;200MHz domain requires positive margin.',
        clocks_MHz=dict(CPU=125, NPU=100, application_DMA=200, native_DDR=125, video=74.25),
        synthesis_threads=4, serial_EDA=True, CPU_core_changes=False,
        full74_profile='accepted200MHz+video nominal', performance_cycles_max=BASE_CYCLES,
        application_setup_min_ns=0.0, all_hold_min_ns=0.0,
        physical=False, board=False, goal_active=False))
    old = q.read(PARENT / 'INPUT_MANIFEST.json')
    assert q.sha(PARENT / 'runner.py') == old['runner_sha256']
    rows, changes = [], []
    for entry in old['inputs']:
        source = q.windows_path(entry['path'])
        assert q.sha(source) == entry['sha256'], source
        target = SIM / entry['role'] / source.name
        target.parent.mkdir(exist_ok=True)
        replacement = replacements.get(source.name, source) if entry['role'] == 'rtl' else source
        if source.name == seq.ENDPOINT and entry['role'] == 'rtl':
            target.write_text(endpoint_adapter(source.read_text(encoding='utf-8')), encoding='utf-8')
        elif source.name == 'tb_graph74.sv' and OUT.name.endswith(('R4', 'R5')):
            text = q.one(source.read_text(), '.BOOT_INIT_FILE("")', '.BOOT_INIT_FILE("firmware.memh")')
            text = q.one(text, '$readmemh(boot,cpu.u_boot_sram.mem_i);$readmemh(boot,cpu.u_boot_sram.mem_d);',
                         '// Actual Boot images initialize from the same firmware file through their production INIT_FILE ports.')
            text = q.one(text, ' cpu_ddr_storage_subsystem #(', " GTP_GRS GRS_INST(.GRS_N(1'b1));\n cpu_ddr_storage_subsystem #(")
            target.write_text(text, encoding='utf-8')
        else:
            shutil.copyfile(replacement, target)
        digest = q.sha(target)
        if digest != entry['sha256']:
            changes.append(dict(name=source.name, sha256=digest, before=entry['sha256'],
                                selected_from=str(replacement), endpoint_adapter=source.name == seq.ENDPOINT))
        rows.append(dict(entry, path=q.linux_path(target), sha256=digest,
                         previous_sha256=entry['sha256']))
    expected = set(replacements) | {seq.ENDPOINT}
    if OUT.name.endswith(('R4', 'R5')):
        expected.add('tb_graph74.sv')
        vendor = Path('D:/pango/PDS_2025.2-ads/arch/vendor/pango/verilog/simulation')
        for name in ['GTP_GRS.v', 'GTP_DRM36K_E1.v']:
            target = SIM / 'rtl' / name
            shutil.copyfile(vendor / name, target)
            if name == 'GTP_DRM36K_E1.v' and OUT.name.endswith('R5'):
                from s46_bram_model_gate import specialize
                official = SIM / 'provenance' / name
                shutil.copyfile(vendor / name, official)
                target.write_text(specialize(target.read_text()), encoding='utf-8')
                rows.append(dict(role='provenance', path=q.linux_path(official), sha256=q.sha(official),
                                 original=str(vendor / name), unmodified_official_model=True))
            rows.append(dict(role='rtl', path=q.linux_path(target), sha256=q.sha(target),
                             original=str(vendor / name), official_primitive_model=True,
                             unused_cascade_specialization=OUT.name.endswith('R5')))
    assert {r['name'] for r in changes} == expected
    # One optional local6 run and the unchanged complete74 oracle run share a binary.
    runner = (PARENT / 'runner.py').read_text()
    if OUT.name.endswith(('R4', 'R5')):
        patch = '''\nreplace_once("v=obj/str(stress);v.mkdir(exist_ok=True);shutil.copyfile(mems[0],v/'silu.mem');", "v=obj/str(stress);v.mkdir(exist_ok=True);shutil.copyfile(out/'firmware.memh',v/'firmware.memh');shutil.copyfile(mems[0],v/'silu.mem');")\n'''
        runner = q.one(runner, 'exec(compile(source, str(__file__), "exec"), globals())', patch + '\nexec(compile(source, str(__file__), "exec"), globals())')
    (SIM / 'runner.py').write_text(runner, encoding='utf-8')
    provenance = SIM / 'provenance/s46_combined_system.py'
    shutil.copyfile(__file__, provenance)
    rows.append(dict(role='provenance', path=q.linux_path(provenance), sha256=q.sha(provenance)))
    q.save(SIM / 'INPUT_MANIFEST.json', dict(old, timestamp=q.now(),
        variant=SIM.name.lower(), inputs=rows,
        runner_sha256=q.sha(SIM / 'runner.py'), parent_manifest_sha256=q.sha(PARENT / 'INPUT_MANIFEST.json'),
        combined_changes=changes, local_evidence=evidence,
        simulation_compile_threads=4, performance_cycles_max=BASE_CYCLES,
        promoted=False, selected_changed=False))
    q.save(OUT / 'COMBINED_INPUT.json', dict(timestamp=q.now(), path=str(SIM),
        manifest_sha256=q.sha(SIM / 'INPUT_MANIFEST.json'), changes=changes,
        local_evidence=evidence, CPU_core_unchanged=True, promoted=False))
    print(json.dumps(dict(prepared=str(SIM), changed=[r['name'] for r in changes])), flush=True)


def verify_sim():
    m = q.read(SIM / 'INPUT_MANIFEST.json')
    assert q.sha(SIM / 'runner.py') == m['runner_sha256']
    for entry in m['inputs']:
        assert q.sha(q.windows_path(entry['path'])) == entry['sha256'], entry['path']
    return m


def run_full():
    verify_sim()
    if OUT.name.endswith('R5'):
        assert q.read(OUT / 'MODEL_GATE/RESULT.json')['passed']
    assert not (OUT / 'FULL74_LAUNCH.json').exists()
    q.save(q.ROUND / 'LIVE.json', dict(timestamp=q.now(), stage='T11_full74_app200_video',
        active_eda=True, threads=4, promoted=False, goal_active=False))
    try:
        with full.serial_lease(simulation=True):
            launch = c.run(['wsl.exe', '-d', full.contract()['wsl_distribution'], '--', 'python3',
                q.linux_path(SIM / 'runner.py'), '--input-manifest', q.linux_path(SIM / 'INPUT_MANIFEST.json')],
                SIM, SIM / 'launcher.log', timeout=7200)
        q.save(OUT / 'FULL74_LAUNCH.json', launch)
        assert launch['exit_code'] == 0, (SIM / 'launcher.log').read_text(errors='replace')[-7000:]
        review_full()
    finally:
        q.save(q.ROUND / 'LIVE.json', dict(timestamp=q.now(), stage='T11_full74_review',
            active_eda=False, promoted=False, goal_active=False))


def review_full():
    m = verify_sim()
    digest = q.sha(SIM / 'INPUT_MANIFEST.json')
    found = [f for f in (q.P125 / 'results').glob('*_graph74_' + SIM.name.lower() + '/RESULT.json')
             if q.read(f).get('prepared_source_manifest_sha256') == digest]
    assert len(found) == 1, found
    result = found[0]
    r = q.read(result)
    v = r['measurements'][0]
    assert r['CPU74_nominal_function_pass'] and r['application_mhz'] == 200
    assert r['cpu_mhz'] == 125 and r['npu_mhz'] == 100 and r['ddr_model']['video_enabled']
    assert v['cycles'] <= BASE_CYCLES and v['cycle_gate_pass'], v
    for entry in m['inputs']:
        if entry['role'] != 'provenance':
            assert r['source_sha256'][entry['path']] == entry['sha256'], entry['path']
    for run in r['runs']:
        assert run['exit_code'] == 0 and q.sha(result.parent / run['log']) == run['sha256']
    q.save(OUT / 'FULL74_REVIEW.json', dict(timestamp=q.now(), passed=True,
        result=str(result), result_sha256=q.sha(result), manifest_sha256=digest,
        measured_cycles=v['cycles'], baseline_cycles=BASE_CYCLES,
        saved_cycles=BASE_CYCLES-v['cycles'], exact_performance_nonregression=True,
        measurements=v, application_mhz=200, video=True, same_selected_source_hashes=True,
        CPU_core_unchanged=True, physical=False, promoted=False))
    print(json.dumps(dict(full74_pass=True, cycles=v['cycles'], utilization=v['useful_utilization'])), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare', 'run_full', 'review_full'])
    parser.add_argument('--revision', choices=['R1', 'R2', 'R3', 'R4', 'R5'], default='R5')
    args = parser.parse_args()
    OUT = q.ROUND / ('T11_COMBINED_SYSTEM_' + args.revision)
    SIM = q.P125 / ('analysis/RESOURCE_T11_COMBINED_SYSTEM_' + args.revision)
    BUILD = LOCAL / ('T11_COMBINED_SYSTEM_' + args.revision)
    globals()[args.action]()
