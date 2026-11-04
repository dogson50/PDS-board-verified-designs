"""I05 consumes an explicit frozen child selection over the retained I04."""
import argparse
from pathlib import Path

import dma_qos_optimize as q
import resource_goal31_combined as base
import resource_goal31_combined_bias as bias
import resource_goal31_combined_retirement as retirement
import resource_goal31_window as goal

SELECTION = goal.OUT/'I05_CHILD_SELECTION.json'
COMMON_DRIVER = Path(base.__file__)
RETIREMENT_DRIVER = Path(retirement.__file__)
ORIGINAL_CONFIG_BENCH = retirement.configuration_bench
selected = None


def evidence_path(value):
    return q.windows_path(q.linux_path(Path(str(value).replace('\\', '/'))))


def parameter_text(parameters):
    assert all(isinstance(value, int) for value in parameters.values())
    return ','.join('.'+name+'('+str(value)+')' for name,value in parameters.items())


def fabric_change(text):
    text = bias.fabric_change(text)
    params = selected['children']['frontend'].get('integration_parameters', {})
    if params:
        text = q.one(text, '.UNIFIED_BIAS_PORT(1)) runtime(',
                     '.UNIFIED_BIAS_PORT(1),'+parameter_text(params)+') runtime(')
    if 'weights' in selected['children']:
        text = q.one(text, 'p125_runtime_weights #(.PACKED_PHYSICAL(2)) weights(',
                     'p125_runtime_weights #(.PACKED_PHYSICAL(2),.MERGE_WRITES(1)) weights(')
    return text


def job_change(text):
    text = retirement.job_change(text)
    params = selected['children']['mirror']['integration_parameters']
    text = q.one(text, ' p125_runtime_mirror_external mirror(',
                 ' p125_runtime_mirror_external #('+parameter_text(params)+') mirror(\n'
                 '  .cfg_prepared_group_bytes(runtime_pixels_prepared<<4),')
    if 'weights' in selected['children']:
        text = q.one(text, '.COALESCE_IC4(1),.PACKED_PHYSICAL(2)) weights(',
                     '.COALESCE_IC4(1),.PACKED_PHYSICAL(2),.MERGE_WRITES(1)) weights(')
    if 'upsample' in selected['children']:
        params = selected['children']['upsample']['integration_parameters']
        text = q.one(text, ' p125_graph74_upsample upsample(',
                     ' p125_graph74_upsample #('+parameter_text(params)+') upsample(')
    return text


def configuration_bench(job, window_variant):
    text, checks = ORIGINAL_CONFIG_BENCH(job, window_variant)
    tables = {row['op']: row for row in base.plans.tables()[0]}
    for row in checks:
        table = tables[row['op']]
        end = text.index(f'$fatal(1,"R31_CONFIG_ORACLE mirror mode op={row["op"]}");')
        end = text.index('\n', end)
        pixels = table['height']*table['width']
        addition = f'\nif(dut.mirror.group_bytes!==32\'d{pixels*16})$fatal(1,"R31_CONFIG_ORACLE mirror bytes op={row["op"]}");'
        if table['kind'] == 1:
            addition += f'\nif(dut.retire.pixels!==32\'d{pixels})$fatal(1,"R31_CONFIG_ORACLE retire pixels op={row["op"]}");'
        if table['kind'] == 4:
            addition += f'\nif(dut.upsample.width!==16\'d{table["src_w"]}||dut.upsample.groups!==16\'d{table["cin"]//16})$fatal(1,"R31_CONFIG_ORACLE upsample shape op={row["op"]}");'
        text = text[:end]+addition+text[end:]
        row['output_pixels'] = pixels
        row['mirror_group_bytes'] = pixels*16
    return text, checks


def runner_change(text):
    patch = '''replace_once("m['cycle_gate_pass']=m['cycles']<=6123492",
 "m['cycle_gate_pass']=m['cycles']<=int(batch['performance_cycles_max'])")
'''
    return q.one(text, 'exec(compile(source, str(__file__), "exec"), globals())',
                 patch+'\nexec(compile(source, str(__file__), "exec"), globals())')


def configure():
    global selected
    selected = q.read(SELECTION)
    retained = q.read(goal.OUT/'I04_ACCEPTANCE.json')
    assert selected['parent'] == retained['candidate'] == 'I04_RETIREMENT_COMBINED'
    assert retained['passed']
    assert selected['performance_cycles_max'] == retained['npu_cycles'] == 6111732
    assert selected['reviewed'] and selected['children'].keys() >= {'frontend', 'mirror', 'retire'}
    retirement.configure()
    evidence = []
    allowed_names = {
        'frontend': 'p125_graph74_frontend.sv', 'mirror': 'p125_runtime_mirror_external.sv',
        'retire': 'p125_graph74_retire.sv', 'weights': 'p125_runtime_weights.sv',
        'shared': 'p125_shared_compute4.sv', 'upsample': 'p125_graph74_upsample.sv'}
    for key, row in selected['children'].items():
        directory = q.windows_path(row['directory'])
        assert row['directory'].startswith('/mnt/'), 'Store portable Linux paths in the frozen selection.'
        assert directory.resolve().is_relative_to(base.ROOT.resolve())
        local = base.local_candidate(directory, row['required_modes'])
        assert local['manifest_sha256'] == row['manifest_sha256']
        assert local['result_sha256'] == row['result_sha256']
        result = q.read(directory/'RESULT.json')
        for field, digest in [('snr', 'snr_sha256'), ('mapped_netlist', 'mapped_netlist_sha256')]:
            assert q.sha(evidence_path(result[field])) == result[digest]
        source = directory/row['source']
        assert source.name == allowed_names[key]
        assert q.sha(source) == row['source_sha256']
        if row.get('memory_layout_changed'):
            native = q.windows_path(row['native_result'])
            assert q.sha(native) == row['native_result_sha256']
            native_result = q.read(native)
            assert native_result['passed']
            native_manifest = native.parent/'INPUT_MANIFEST.json'
            assert q.sha(native_manifest) == native_result['input_manifest_sha256']
            native_inputs = q.read(native_manifest)
            for name, digest in native_inputs['files'].items():
                assert q.sha(native.parent/name) == digest
            candidate = native_inputs['source_screens']['candidate']
            assert candidate['input_manifest_sha256'] == local['manifest_sha256']
            assert candidate['mapped_netlist_sha256'] == result['mapped_netlist_sha256']
            assert native_result['actual_mapped_native_original_candidate']
            assert not native_result['official_models_modified']
        base.EXTRA_REPLACEMENTS[source.name] = source
        evidence.append(local)
    base.OUT = goal.OUT/'I05_GEOMETRY_COMBINED'
    base.SIM = q.P125/'analysis/RESOURCE_R31_I05'
    base.EP = base.ROOT/'I05/endpoint'
    base.BASE_EP = base.ROOT/'I04/endpoint'
    base.TAG = 'I05'
    base.SOURCE_TRANSFORMS.update({'p125_graph74_job.sv': job_change, 'p125_graph74_fabric.sv': fabric_change})
    base.configuration_bench = configuration_bench
    base.RUNNER_TRANSFORM = runner_change
    base.EXTRA_LOCAL_EVIDENCE += evidence
    base.EXTRA_PROVENANCE += [RETIREMENT_DRIVER, SELECTION]
    base.EXTRA_PROVENANCE = list(dict.fromkeys(base.EXTRA_PROVENANCE))
    assert COMMON_DRIVER in base.EXTRA_PROVENANCE
    base.__file__ = __file__
    return evidence


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare', 'local', 'linux_local', 'synth', 'collect', 'full', 'review', 'queue'])
    parser.add_argument('--queued-action', choices=['local', 'synth', 'full'], default='synth')
    args = parser.parse_args()
    evidence = configure()
    if args.action == 'prepare':
        base.prepare('pointer+count_width+data_ports', 'pixels')
        q.save(base.OUT/'GEOMETRY_SELECTION.json', dict(timestamp=q.now(), selected=evidence,
            parent='I04_RETIREMENT_COMBINED', performance_cycles_max=6111732,
            selection_sha256=q.sha(SELECTION), source_bound_children=True,
            full74=False, physical=False, promoted=False))
    elif args.action == 'queue':
        base.queue(args.queued_action)
    else:
        getattr(base, args.action)()
