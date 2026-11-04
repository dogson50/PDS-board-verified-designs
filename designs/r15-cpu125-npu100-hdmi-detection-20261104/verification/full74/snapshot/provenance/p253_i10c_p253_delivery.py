"""Source-bound RGB565 selected combination and physical-screen preparation."""
import argparse
from pathlib import Path
import re
import shutil
import traceback

import i10c_p237_video_address as parent
import i10c_p238_rgb565_full74 as full_parent

q, c, soc = parent.q, parent.c, parent.soc
ROOT = parent.BASE / 'P253_DELIVERY_GOAL_R1'
LABEL = 'I10C_SOC_RGB565_R15'
BUILD = soc.BUILD_ROOT / LABEL
RECORD = soc.OUT / LABEL
SIM = q.P125 / 'analysis/P253_RGB565_SELECTED_FULL74_R1'
SIMOUT = ROOT / 'full74'
FIFO = soc.OUT / 'P250_VIDEO_LUT_R4/fifo/last'
OVERLAY = soc.OUT / 'P243_BBOX_CAPACITY_R1/overlay/boxes8'


def record(path):
    return dict(path=str(path), sha256=q.sha(path))


def status(stage, **extra):
    old = q.read(ROOT / 'LIVE.json') if (ROOT / 'LIVE.json').exists() else {}
    old.update(timestamp=q.now(), stage=stage, **extra)
    q.save(ROOT / 'LIVE.json', old)


def sources(build):
    return parent.parent.old.retained.assembly.production.compiled(build)


def mmio_body(text):
    matches = re.findall(r'(?ms)^module p232_board_mmio\(.*?^endmodule', text)
    assert len(matches) == 1
    return matches[0]


def selected_gate(directory):
    m = q.read(directory / 'INPUT_MANIFEST.json')
    for name, digest in m['files'].items():
        assert q.sha(directory / name) == digest, (directory, name)
    for name in ['RESULT.json', 'FUNCTION_RESULT.json']:
        result = q.read(directory / name)
        if name == 'FUNCTION_RESULT.json':
            assert result['passed'], directory
            assert result['source_manifest_sha256'] == q.sha(directory / 'INPUT_MANIFEST.json')
    return record(directory / 'INPUT_MANIFEST.json')


def prepare():
    parent.verify()
    assert not BUILD.exists() and not RECORD.exists()
    gates = dict(fifo=selected_gate(FIFO), overlay=selected_gate(OVERLAY))
    parent.parent.clone(parent.LABEL, LABEL)
    (BUILD / 'map_link.tcl').unlink()
    RECORD.mkdir()
    compiled = {p.name:p for p in sources(BUILD).values()}
    npu = BUILD / 'snapshot/npu_c10'
    shutil.copyfile(OVERLAY / 'rtl/p125_hdmi_bbox_overlay.sv', compiled['p125_hdmi_bbox_overlay.sv'])
    mmio = compiled['p232_board_video.sv']
    original = mmio.read_text()
    selected_mmio = mmio_body((OVERLAY / 'rtl/p232_board_mmio.sv').read_text())
    text, count = re.subn(r'(?m)^module p232_board_mmio\(.*?^endmodule',
        lambda _: selected_mmio,
        original, flags=re.S)
    assert count == 1
    mmio.write_text(text, encoding='ascii')
    top = compiled['colorbar2hdmi_ddr_test.sv']
    top.write_text(q.one(top.read_text(), '.MAX_BOXES (64)', '.MAX_BOXES (8)'), encoding='utf-8')

    # Alpha-renamed selected leaves isolate the display change from other FIFOs.
    fifo = (FIFO / 'rtl/sfifo.v').read_text()
    dedicated_fifo = q.one(fifo, 'module sfifo #(', 'module p253_video_sfifo #(')
    (npu / 'p253_video_sfifo.v').write_text(dedicated_fifo, encoding='ascii')
    rfifo = (FIFO / 'rtl/RFIFO_VIDEO.v').read_text()
    dedicated_rfifo = q.one(rfifo, 'module RFIFO_VIDEO#(', 'module p253_video_rfifo#(')
    dedicated_rfifo = q.one(dedicated_rfifo, 'sfifo #(\n', 'p253_video_sfifo #(\n')
    (npu / 'p253_video_rfifo.v').write_text(dedicated_rfifo, encoding='utf-8')
    dma = compiled['DMA4DDR_ctrl_v1.sv']
    dma.write_text(q.one(dma.read_text(),
        'if (ENABLE_R0 != 0) begin : g_r0_enabled\nRFIFO_VIDEO #(',
        'if (ENABLE_R0 != 0) begin : g_r0_enabled\np253_video_rfifo #('), encoding='utf-8')
    assert '.R0_DATAWIDTH     (16)' in top.read_text()
    assert 'parameter integer R0_BUFDEPTH     = 2048' in dma.read_text()
    assert q.sha(compiled['sfifo.v']) == q.sha(parent.BUILD / compiled['sfifo.v'].relative_to(BUILD))
    assert q.sha(compiled['RFIFO_VIDEO.v']) == q.sha(parent.BUILD / compiled['RFIFO_VIDEO.v'].relative_to(BUILD))

    flow = (BUILD / 'run.tcl').read_text()
    added = ''.join('add_design {' + (npu / name).as_posix() + '} -library work\n'
                    for name in ['p253_video_sfifo.v', 'p253_video_rfifo.v'])
    flow = q.one(flow, 'set_option max_threads 4\n', 'set_option max_threads 4\n' + added)
    (BUILD / 'run.tcl').write_text(flow, encoding='utf-8')
    fdc = BUILD / 'dma_video.fdc'
    text = fdc.read_text()
    for name in ['wptr_gray_rsync1', 'rptr_gray', 'rptr_bin']:
        text = text.replace('r0HDMIbuf_fifo*.' + name, 'r0HDMIbuf_fifo*.*' + name)
    fdc.write_text(text, encoding='ascii')
    fdc = npu / 'module.fdc'
    text = fdc.read_text() + '''
# P253 selected display FIFO: payload held until Gray-published word is read.
set_max_delay -datapath_only 4.0 -from [get_cells {u_dma.g_r0_enabled.u_r0fifo_video.r0HDMIbuf_fifo.video_high*}] -to [get_clocks {pix_clk}]
set_false_path -hold -from [get_cells {u_dma.g_r0_enabled.u_r0fifo_video.r0HDMIbuf_fifo.video_high*}] -to [get_clocks {pix_clk}]
# P243 config FIFO payload is stable before synchronized pointer publication.
set_max_delay -datapath_only 4.0 -from [get_cells {u_readout.u_overlay.config_cdc.u_fifo.mem*}] -to [get_pins {u_readout.u_overlay.config_cdc.u_fifo.rd_data[*]/D[*]}]
set_false_path -hold -from [get_cells {u_readout.u_overlay.config_cdc.u_fifo.mem*}] -to [get_pins {u_readout.u_overlay.config_cdc.u_fifo.rd_data[*]/D[*]}]
'''
    fdc.write_text(text, encoding='ascii')
    frozen_cpu = q.read(parent.BUILD / 'INPUT_MANIFEST.json')['frozen_CPU_files']
    for row in frozen_cpu:
        assert q.sha(BUILD / row['path']) == row['sha256']
    changes = []
    for path in sources(BUILD).values():
        old = parent.BUILD / path.relative_to(BUILD)
        if not old.exists() or q.sha(old) != q.sha(path):
            changes.append(dict(path=path.relative_to(BUILD).as_posix(), sha256=q.sha(path),
                                parent_sha256=q.sha(old) if old.exists() else None))
    shutil.copyfile(__file__, ROOT / 'preparer.py')
    soc.save_manifest(BUILD, parent=str(parent.BUILD), parent_manifest_sha256=q.sha(parent.BUILD / 'INPUT_MANIFEST.json'),
        frozen_CPU_files=frozen_cpu, selected_local_gates=gates, changes=changes,
        CPU_core_changed=False, CPU_wrapper_changed=False, driver_sha256=q.sha(Path(__file__)),
        video_format='RGB565 little-endian', selected_display_boxes=8,
        display_FIFO_words256=128, display_FIFO_split_BRAM_LUTRAM=True,
        other_DMA_FIFOs_changed=False, video_IO_budget_complete=False,
        vendor_timing_checks_waived=False)
    q.save(ROOT / 'PREPARED.json', dict(timestamp=q.now(), manifest=record(BUILD / 'INPUT_MANIFEST.json'),
        changes=changes, selected_local_gates=gates, physical=False, promoted=False))
    status('prepared', system_manifest=record(BUILD / 'INPUT_MANIFEST.json'))
    verify()
    print(dict(prepared=str(BUILD), changed_compiled_sources=len(changes)), flush=True)


def verify():
    parent.verify()
    m = soc.verify_files(BUILD)
    assert q.sha(Path(__file__)) == m['driver_sha256'] == q.sha(ROOT / 'preparer.py')
    for row in m['frozen_CPU_files']:
        assert q.sha(BUILD / row['path']) == row['sha256']
    for key, directory in [('fifo', FIFO), ('overlay', OVERLAY)]:
        assert m['selected_local_gates'][key] == selected_gate(directory)
    compiled = {p.name:p for p in sources(BUILD).values()}
    assert len(compiled) == len(sources(BUILD)), 'Duplicate compiled basenames'
    assert compiled['p125_hdmi_bbox_overlay.sv'].read_bytes() == (OVERLAY/'rtl/p125_hdmi_bbox_overlay.sv').read_bytes()
    board = compiled['p232_board_video.sv'].read_text()
    original_board = (parent.BUILD / compiled['p232_board_video.sv'].relative_to(BUILD)).read_text()
    assert mmio_body(board) == mmio_body((OVERLAY/'rtl/p232_board_mmio.sv').read_text())
    assert board.replace(mmio_body(board), '') == original_board.replace(mmio_body(original_board), '')
    for name in ['sfifo.v', 'RFIFO_VIDEO.v']:
        assert q.sha(compiled[name]) == q.sha(parent.BUILD / compiled[name].relative_to(BUILD))
    expected = (FIFO/'rtl/sfifo.v').read_text()
    actual = compiled['p253_video_sfifo.v'].read_text().replace('module p253_video_sfifo #(', 'module sfifo #(')
    assert actual == expected
    assert '.R0_DATAWIDTH     (16)' in compiled['colorbar2hdmi_ddr_test.sv'].read_text()
    assert 'parameter integer R0_BUFDEPTH     = 2048' in compiled['DMA4DDR_ctrl_v1.sv'].read_text()
    expected = (FIFO/'rtl/RFIFO_VIDEO.v').read_text()
    actual = compiled['p253_video_rfifo.v'].read_text().replace('module p253_video_rfifo#(', 'module RFIFO_VIDEO#(').replace('p253_video_sfifo #(\n', 'sfifo #(\n')
    assert actual == expected
    return m


def synth():
    verify()
    assert not (RECORD / 'PROCESS.json').exists()
    status('system_synthesis4_running')
    with c.serial_lease(synthesis=True):
        process = c.run([c.contract()['required_tools']['pds_shell'], '-file', BUILD/'run.tcl'],
                        BUILD, RECORD/'pds.log', timeout=10800)
    q.save(RECORD/'PROCESS.json', process)
    soc.collect(LABEL)
    result = parent.parent.old.qualify_capacity_record(RECORD/'RESULT.json')
    rows = result['timing']['timing_rows']
    setups = [r for r in rows if r['section'].startswith('Setup Summary')]
    review = dict(timestamp=q.now(), manifest=record(BUILD/'INPUT_MANIFEST.json'),
        result=record(RECORD/'RESULT.json'), metrics=result['metrics'], timing_rows=rows,
        negative_rows=result['negative_rows'], all_setup_nonnegative=bool(setups) and all(r['wns_ns']>=0 and not r['failing'] for r in setups),
        physical=False, video_IO_qualified=False)
    q.save(ROOT/'SYSTEM_REVIEW.json', review)
    status('system_synthesis4_complete', all_setup_nonnegative=review['all_setup_nonnegative'])
    print(dict(metrics={k:review['metrics'][k] for k in ['lut','ff','bram36eq','apm']}, negatives=review['negative_rows']), flush=True)


def sim_prepare():
    verify()
    previous = full_parent.verify()
    fixture = full_parent.SIM / 'rtl/shared_dma_fixture.sv'
    assert 'R0_BUFDEPTH' not in fixture.read_text(), 'Review FIFO geometry override before freezing'
    assert not SIM.exists() and not SIMOUT.exists()
    SIM.mkdir(); SIMOUT.mkdir()
    compiled = {p.name:p for p in sources(BUILD).values()}
    inputs, changes = [], []
    for row in previous['inputs']:
        source = q.windows_path(row['path'])
        chosen = compiled.get(source.name, source) if row['role'] in ['rtl','physical_clock_rtl'] else source
        target = SIM / row['role'] / source.name
        target.parent.mkdir(exist_ok=True)
        shutil.copyfile(chosen, target)
        digest = q.sha(target)
        inputs.append(dict(role=row['role'], path=q.linux_path(target), sha256=digest, selected_from=str(chosen)))
        if digest != row['sha256']:
            changes.append(dict(file=source.name, parent_sha256=row['sha256'], sha256=digest))
    for name in ['p253_video_sfifo.v', 'p253_video_rfifo.v']:
        source = compiled[name]; target = SIM/'rtl'/name
        shutil.copyfile(source, target)
        inputs.append(dict(role='rtl', path=q.linux_path(target), sha256=q.sha(target), selected_from=str(source)))
    for source in [BUILD/'INPUT_MANIFEST.json', ROOT/'PREPARED.json', Path(__file__)]:
        target = SIM/'provenance'/('p253_' + source.name)
        shutil.copyfile(source, target)
        inputs.append(dict(role='provenance', path=q.linux_path(target), sha256=q.sha(target), selected_from=str(source)))
    shutil.copyfile(full_parent.SIM/'runner.py', SIM/'runner.py')
    manifest = dict(previous)
    manifest.update(timestamp=q.now(), variant='p253_rgb565_selected_full74_r1', inputs=inputs,
        runner_sha256=q.sha(SIM/'runner.py'), performance_cycles_max=5831410,
        system_manifest=record(BUILD/'INPUT_MANIFEST.json'), selected_display_local_gates=q.read(BUILD/'INPUT_MANIFEST.json')['selected_local_gates'])
    q.save(SIM/'INPUT_MANIFEST.json', manifest)
    q.save(SIMOUT/'PREPARED.json', dict(timestamp=q.now(), manifest=record(SIM/'INPUT_MANIFEST.json'), changes=changes,
        display_coverage='Real DMA/R0 FIFO/video service and NPU in full74; renderer and MMIO covered by exact-body source-bound P243 local gates.'))
    sim_verify()
    print(dict(prepared=str(SIM), changed_shared_sources=changes), flush=True)


def sim_verify():
    verify()
    m = q.read(SIM/'INPUT_MANIFEST.json')
    assert m['system_manifest'] == record(BUILD/'INPUT_MANIFEST.json')
    assert m['runner_sha256'] == q.sha(SIM/'runner.py')
    for row in m['inputs']:
        assert q.sha(q.windows_path(row['path'])) == row['sha256'], row['path']
    return m


def full74():
    sim_verify()
    status('full74_simulation4_running')
    with c.serial_lease(simulation=True):
        result = c.run(['wsl.exe','-d',c.contract()['wsl_distribution'],'--','python3',q.linux_path(SIM/'runner.py'),
            '--input-manifest',q.linux_path(SIM/'INPUT_MANIFEST.json')], SIM, SIMOUT/'launcher.log', timeout=10800)
    q.save(SIMOUT/'PROCESS.json', result)
    assert result['exit_code'] == 0, (SIMOUT/'launcher.log').read_text(errors='replace')[-6000:]
    full_review()


def full_review():
    m = sim_verify(); identity = q.sha(SIM/'INPUT_MANIFEST.json')
    found = [p for p in (q.P125/'results').glob('*_graph74_'+m['variant']+'/RESULT.json')
             if q.read(p).get('prepared_source_manifest_sha256') == identity]
    assert len(found) == 1, found
    path = found[0]; result = q.read(path)
    assert result['CPU74_nominal_function_pass']
    measured = result['measurements'][0]
    for key, value in dict(ops=74,conv=63,raw32=15097600,useful=4371456000,peak=1024,detections=4,verified_bytes=17555200).items():
        assert measured[key] == value, (key, measured.get(key))
    text = (path.parent/'nominal.log').read_text()
    assert 'RGB565_LIVE_VIDEO source_read_bytes=921600' in text and 'video_underflows=0' in text
    for row in m['inputs']:
        if row['role'] not in ['physical_clock_rtl','provenance']:
            assert result['source_sha256'][row['path']] == row['sha256']
    for row in result['runs']:
        assert row['exit_code'] == 0 and q.sha(path.parent / row['log']) == row['sha256']
    review = dict(timestamp=q.now(), function_pass=True,
        performance_pass=measured['cycles']<=m['performance_cycles_max'],
        cycle_delta_vs_R14=measured['cycles']-5831410,
        source_manifest=record(SIM/'INPUT_MANIFEST.json'), system_manifest=m['system_manifest'],
        result=record(path), measurements=measured, physical=False, video_IO_qualified=False)
    q.save(SIMOUT/'FULL74_REVIEW.json', review)
    status('full74_complete', full74_function_pass=True, full74_performance_pass=review['performance_pass'])
    print(dict(function_pass=True, performance_pass=review['performance_pass'], NPU_cycles=measured['cycles'], delta=review['cycle_delta_vs_R14']), flush=True)


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('action', choices=['prepare','verify','synth','sim_prepare','sim_verify','full74','full_review'])
    action = ap.parse_args().action
    try:
        globals()[action]()
    except BaseException:
        ROOT.mkdir(exist_ok=True)
        q.save(ROOT/(action+'_FAILURE.json'), dict(timestamp=q.now(), traceback=traceback.format_exc()))
        raise
