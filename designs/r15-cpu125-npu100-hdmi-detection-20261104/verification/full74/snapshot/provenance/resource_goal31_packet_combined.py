"""R16 checks packet padding together with the frozen R13 frontend geometry."""
import argparse
import os
from pathlib import Path

import dma_qos_optimize as q
import resource_goal31_packet_padding as packet
import resource_goal31_window as goal

ROOT = Path('E:/PDS_CPU/R31/R16' if os.name == 'nt' else '/mnt/e/PDS_CPU/R31/R16')
PARENT = ROOT.parent/'I05/endpoint'
OUT = goal.OUT/'R16_PACKET_COMBINED'
COMPOSITE = packet.composite


def composite(frontend, merge, bits, lsb, original=False):
    text = COMPOSITE(frontend, merge, bits, lsb, original)
    return q.one(text, '.UNIFIED_BIAS_PORT(1)',
                 '.UNIFIED_BIAS_PORT(1),.BOUND_K(1),.BOUND_G(1),.BOUND_B(1)')


def configure():
    packet.ROOT = ROOT
    packet.PARENT = PARENT
    packet.OUT = OUT
    packet.composite = composite
    packet.__file__ = __file__


def prepare(variant):
    goal.deadline()
    assert q.read(goal.OUT/'I04_ACCEPTANCE.json')['passed']
    parent = q.read(PARENT/'INPUT_MANIFEST.json')
    for name, digest in parent['files'].items():
        assert q.sha(PARENT/name) == digest, name
    selection = goal.OUT/'I05_CHILD_SELECTION.json'
    selected = q.read(selection)['children']['frontend']
    assert q.sha(PARENT/'rtl/p125_graph74_frontend.sv') == selected['source_sha256']
    assert selected['integration_parameters'] == dict(BOUND_K=1, BOUND_G=1, BOUND_B=1)
    packet.prepare(variant)
    directory = ROOT/variant
    manifest = q.read(directory/'INPUT_MANIFEST.json')
    manifest.update(retained_parent='I04_RETIREMENT_COMBINED',
        assembly_snapshot='I05; unpromoted immutable compatible-child assembly only',
        assembly_manifest_sha256=q.sha(PARENT/'INPUT_MANIFEST.json'),
        child_selection_sha256=q.sha(selection),
        frontend_parameters=dict(BOUND_K=1, BOUND_G=1, BOUND_B=1),
        hypothesis='Combine independently qualified bounded geometry/quad-packed9 weights with packet metadata in native B-page padding; preserve all original capacities, ports and cycles.')
    q.save(directory/'INPUT_MANIFEST.json', manifest)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare', 'queue', 'linux'])
    parser.add_argument('--variant', choices=packet.VARIANTS, default='low14')
    parser.add_argument('--mode', choices=['function', 'negative', 'default'], default='function')
    args = parser.parse_args()
    configure()
    if args.action == 'prepare':
        prepare(args.variant)
    elif args.action == 'linux':
        packet.linux(args.variant, args.mode)
    else:
        packet.queue(args.variant)
