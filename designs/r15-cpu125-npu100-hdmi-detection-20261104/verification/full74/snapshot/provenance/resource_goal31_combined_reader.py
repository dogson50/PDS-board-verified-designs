"""I07 binds the screened Reader encoding to the qualified I06 child assembly."""
import argparse
from pathlib import Path

import dma_qos_optimize as q
import resource_goal31_combined as base
import resource_goal31_combined_geometry as geometry
import resource_goal31_combined_packet as packet
import resource_goal31_reader_keep as reader
import resource_goal31_window as goal

SELECTION = goal.OUT/'I07_READER_SELECTION.json'


def reader_evidence(variant):
    directory, manifest = reader.verify(variant)
    control, _ = reader.verify('control')
    proof = q.read(reader.OUT/'MATH_AUDIT.json')
    assert proof['passed'] and proof['generator_sha256'] == q.sha(reader.__file__)
    batch = q.read(reader.OUT/'RESULT.json')
    assert batch['passed'] and batch['count'] == len(reader.VARIANTS) == 10
    selected_screen = next(r for r in batch['screens'] if r['variant'] == variant)
    assert selected_screen['result_sha256'] == q.sha(directory/'RESULT.json')
    assert selected_screen['input_manifest_sha256'] == q.sha(directory/'INPUT_MANIFEST.json')
    for mode in ['function', 'negative']:
        path = directory/reader.c.detail_name(mode)
        gate = q.read(path)
        assert gate['passed'] and gate['manifest_sha256'] == q.sha(directory/'INPUT_MANIFEST.json')
        assert gate['source_sha256'] == q.sha(directory/'rtl'/(reader.MOD+'.sv'))
        process = gate['compile']
        assert process['exit_code'] == 0
        assert q.sha(geometry.evidence_path(process['log'])) == process['log_sha256']
        assert len(gate['runs']) == (3 if mode == 'function' else 1)
        for run in gate['runs']:
            assert run['passed']
            process = run['run']
            assert q.sha(geometry.evidence_path(process['log'])) == process['log_sha256']
            assert (process['exit_code'] == 0) == (mode == 'function')
        if mode == 'function':
            reference = q.read(control/reader.c.detail_name(mode))
            assert [(r['label'], r['summary']) for r in gate['runs']] == [
                (r['label'], r['summary']) for r in reference['runs']]
    result = q.read(directory/'RESULT.json')
    assert result['input_manifest_sha256'] == q.sha(directory/'INPUT_MANIFEST.json')
    assert result['parameters'] == manifest['parameters']
    for name, digest in result['source_binding'].items():
        assert q.sha(directory/'rtl'/name) == digest
    for field in ['snr', 'mapped_netlist']:
        assert q.sha(geometry.evidence_path(result[field])) == result[field+'_sha256']
    assert q.sha(directory/'module.fdc') == q.sha(control/'module.fdc')
    assert all(r['wns_ns'] >= 0 for key in ['setup', 'hold'] for r in result['metrics'][key])
    ui = next(r for r in result['metrics']['setup'] if r['launch_clock'] == r['capture_clock'] == 'ui_clk')
    assert ui['wns_ns'] >= .4
    original = q.read(control/'RESULT.json')['metrics']
    assert result['metrics']['lut'] < original['lut']
    assert result['metrics']['ff'] <= original['ff']
    assert result['metrics']['bram36eq'] <= original['bram36eq']
    assert result['metrics']['apm'] <= original['apm']
    return dict(directory=q.linux_path(directory), manifest_sha256=q.sha(directory/'INPUT_MANIFEST.json'),
        result_sha256=q.sha(directory/'RESULT.json'), metrics=result['metrics'], parameters=result['parameters'],
        gate_schema='Original FUNCTION_DETAIL_RESULT/NEGATIVE_RESULT manifest_sha256; no evidence rewritten.',
        gate_sha256={mode:q.sha(directory/reader.c.detail_name(mode)) for mode in ['function', 'negative']},
        math_audit_sha256=q.sha(reader.OUT/'MATH_AUDIT.json'))


def selection(variant):
    assert variant in reader.VARIANTS and variant != 'control'
    packet.configure()
    base.verify()
    endpoint = q.read(base.OUT/'ENDPOINT_RESULT.json')
    assert endpoint['all_reported_checks_nonnegative']
    assert endpoint['input_manifest_sha256'] == q.sha(base.EP/'INPUT_MANIFEST.json')
    assert endpoint['capacity']['structural_INT8_lanes'] == 1024
    source = base.EP/'rtl'/(reader.MOD+'.sv')
    assert q.sha(source) == q.sha(reader.PARENT/'rtl'/source.name)
    local = reader_evidence(variant)
    directory = q.windows_path(local['directory'])
    for name in ['axi_cdc_channel.sv', 'async_fifo_gray.sv']:
        assert q.sha(base.EP/'rtl'/name) == q.sha(directory/'rtl'/name), name
    return dict(timestamp=q.now(), variant=variant, retained_parent='I04_RETIREMENT_COMBINED',
        assembly='I06_PACKET_COMBINED; not promoted or used as a functional parent',
        assembly_manifest_sha256=q.sha(base.EP/'INPUT_MANIFEST.json'),
        assembly_endpoint_result_sha256=q.sha(base.OUT/'ENDPOINT_RESULT.json'),
        reader=local, source_sha256=q.sha(directory/'rtl'/source.name),
        performance_cycles_max=6111732, full74=False, physical=False, promoted=False)


def configure():
    chosen = q.read(SELECTION)
    checked = selection(chosen['variant'])
    for name in ['retained_parent', 'assembly_manifest_sha256', 'assembly_endpoint_result_sha256',
                 'reader', 'source_sha256', 'performance_cycles_max']:
        assert chosen[name] == checked[name], name
    directory = q.windows_path(chosen['reader']['directory'])
    source = directory/'rtl'/(reader.MOD+'.sv')
    base.EXTRA_REPLACEMENTS[source.name] = source
    base.EXTRA_LOCAL_EVIDENCE += [dict(chosen['reader'], directory=str(directory))]
    base.EXTRA_PROVENANCE += [Path(packet.__file__), Path(reader.__file__), SELECTION,
                             reader.OUT/'MATH_AUDIT.json', reader.OUT/'RESULT.json']
    base.EXTRA_PROVENANCE = list(dict.fromkeys(base.EXTRA_PROVENANCE))
    base.OUT = goal.OUT/'I07_READER_COMBINED'
    base.SIM = q.P125/'analysis/RESOURCE_R31_I07'
    base.EP = base.ROOT/'I07/endpoint'
    base.BASE_EP = base.ROOT/'I04/endpoint'
    base.TAG = 'I07'
    base.__file__ = __file__


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['select', 'prepare', 'local', 'linux_local', 'synth',
                                          'collect', 'full', 'review', 'queue'])
    parser.add_argument('--variant', choices=reader.VARIANTS, default='count')
    parser.add_argument('--queued-action', choices=['local', 'synth', 'full'], default='synth')
    args = parser.parse_args()
    if args.action == 'select':
        assert not SELECTION.exists()
        q.save(SELECTION, selection(args.variant))
    else:
        configure()
        if args.action == 'prepare':
            base.prepare('pointer+count_width+data_ports', 'pixels')
        elif args.action == 'queue':
            base.queue(args.queued_action)
        else:
            getattr(base, args.action)()
