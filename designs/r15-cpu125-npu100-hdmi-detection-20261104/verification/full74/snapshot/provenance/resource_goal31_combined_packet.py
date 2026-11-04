"""I06 freezes the locally/native-qualified packet and geometry combination."""
import argparse
from pathlib import Path

import dma_qos_optimize as q
import resource_goal31_combined as base
import resource_goal31_combined_geometry as geometry
import resource_goal31_packet_combined as packet
import resource_goal31_packet_weight_native as weight
import resource_goal31_window as goal

SELECTION = goal.OUT/'I06_PACKET_SELECTION.json'


def native_evidence(path, source_manifest_sha256):
    record = q.read(path)
    assert record['passed'] and record['actual_mapped_native_original_candidate']
    assert not record['official_models_modified']
    manifest_path = path.parent/'INPUT_MANIFEST.json'
    assert record['input_manifest_sha256'] == q.sha(manifest_path)
    manifest = q.read(manifest_path)
    for name, digest in manifest['files'].items():
        assert q.sha(path.parent/name) == digest, name
    bound = manifest.get('source_manifest_sha256')
    if bound is None:
        bound = manifest['source_screens']['candidate']['source_manifest_sha256']
    assert bound == source_manifest_sha256
    return dict(path=q.linux_path(path), result_sha256=q.sha(path),
                input_manifest_sha256=q.sha(manifest_path))


def selection(variant):
    packet.configure()
    directory = packet.packet.verify(variant)
    local = base.local_candidate(directory, ['default','function','negative'])
    result = q.read(directory/'RESULT.json')
    for name in ['snr','mapped_netlist']:
        assert q.sha(geometry.evidence_path(result[name])) == result[name+'_sha256']
    native = native_evidence(packet.OUT/'mapped_native'/(variant+'_r2')/'RESULT.json',local['manifest_sha256'])
    weight_native = native_evidence(weight.OUT/'exact_r16/RESULT.json',local['manifest_sha256'])
    weight_root = geometry.evidence_path(weight.ROOT)
    weight_inputs = weight.verify(weight_root)
    for name, digest in weight_inputs['source_files'].items():
        assert q.sha(directory/'rtl'/name) == digest
    assert q.read(weight_root/'RESULT.json')['input_manifest_sha256'] == q.sha(weight_root/'INPUT_MANIFEST.json')
    return dict(timestamp=q.now(),variant=variant,retained_parent='I04_RETIREMENT_COMBINED',
        directory=q.linux_path(directory),manifest_sha256=local['manifest_sha256'],
        result_sha256=local['result_sha256'],parameters=result['parameters'],
        native_packet=native,native_weight=weight_native,
        sources={name:q.sha(directory/'rtl'/name) for name in
            ['p125_graph74_frontend.sv','p125_packet_merge.sv','p125_stream_fifo.sv']},
        performance_cycles_max=6111732,full74=False,physical=False,promoted=False)


def fabric_change(text):
    text = geometry.fabric_change(text)
    text = q.one(text,' wire[3:0][255:0]packet_wd,packet_rd;',
                 ' wire[3:0][255:0]packet_wd,packet_rd;\n wire[3:0][13:0]packet_meta_wd,packet_meta_rd;')
    text = q.one(text,'.BOUND_B(1)) runtime(','.BOUND_B(1),.PACKET_METADATA(1)) runtime(')
    text = q.one(text,'.packet_rd(packet_rd),.packet_phase(queue_enabled)',
                 '.packet_rd(packet_rd),.packet_meta_wd(packet_meta_wd),.packet_meta_rd(packet_meta_rd),.packet_phase(queue_enabled)')
    text = q.one(text,'p125_phase_packet_merge #(.N(5)) packet_pool(',
                 'p125_phase_packet_merge #(.N(5),.TAIL_META_BITS(14),.TAIL_META_LSB(0)) packet_pool(')
    return q.one(text,'.packet_rd(packet_rd),.clk,.rst_n(queue_rst_n)',
                 '.packet_rd(packet_rd),.packet_meta_wd(packet_meta_wd),.packet_meta_rd(packet_meta_rd),.clk,.rst_n(queue_rst_n)')


def configure():
    chosen = q.read(SELECTION)
    assert chosen['variant'] == 'low14'
    checked = selection(chosen['variant'])
    for key in ['manifest_sha256','result_sha256','parameters','sources','native_packet','native_weight']:
        assert chosen[key] == checked[key],key
    assert chosen['parameters'] == dict(TAIL_META_BITS=14,TAIL_META_LSB=0)
    evidence = geometry.configure()
    directory = q.windows_path(chosen['directory'])
    for name,digest in chosen['sources'].items():
        assert q.sha(directory/'rtl'/name) == digest
        base.EXTRA_REPLACEMENTS[name] = directory/'rtl'/name
    base.EXTRA_LOCAL_EVIDENCE += [base.local_candidate(directory,['default','function','negative'])]
    base.EXTRA_PROVENANCE += [Path(geometry.__file__),Path(packet.__file__),Path(weight.__file__),SELECTION]
    base.EXTRA_PROVENANCE = list(dict.fromkeys(base.EXTRA_PROVENANCE))
    base.OUT = goal.OUT/'I06_PACKET_COMBINED'
    base.SIM = q.P125/'analysis/RESOURCE_R31_I06'
    base.EP = base.ROOT/'I06/endpoint'
    base.BASE_EP = base.ROOT/'I04/endpoint'
    base.TAG = 'I06'
    base.SOURCE_TRANSFORMS['p125_graph74_fabric.sv'] = fabric_change
    base.__file__ = __file__
    return evidence


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action',choices=['select','prepare','local','linux_local','synth','collect','full','review','queue'])
    parser.add_argument('--queued-action',choices=['local','synth','full'],default='synth')
    args = parser.parse_args()
    if args.action == 'select':
        assert not SELECTION.exists()
        q.save(SELECTION,selection('low14'))
    else:
        configure()
        if args.action == 'prepare':
            base.prepare('pointer+count_width+data_ports','pixels')
        elif args.action == 'queue':
            base.queue(args.queued_action)
        else:
            getattr(base,args.action)()
