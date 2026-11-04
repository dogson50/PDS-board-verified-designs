"""Qualify the long-read B16 repair without changing prior frozen evidence."""
from pathlib import Path
import argparse

import i10c_p113_qualification as previous

repair, combined, q = previous.repair, previous.combined, previous.q
OUT = repair.old.ROOT / 'P114_B16_QUALIFICATION_R1'


def configure():
    previous.OUT = OUT
    previous.configure()
    combined.SIM = q.P125 / 'analysis/P114_B16_COMBINED_R1'
    combined.EXTRA_PROVENANCE[Path(__file__).name] = Path(__file__)


def reuse():
    parents = dict(producer='P112_B16_REPAIR_R3', raster_mirror='P112_B16_REPAIR_R3',
                   shared='P112_B16_REPAIR_R2', activation='P110_B16_INTEGRATION_R1',
                   raster_reader='P110_B16_INTEGRATION_R1')
    for gate, parent_name in parents.items():
        current = repair.OUT / 'local' / gate
        parent = repair.old.ROOT / parent_name / 'local' / gate
        assert not (current / 'RESULT.json').exists()
        now, old = q.read(current / 'INPUT_MANIFEST.json'), q.read(parent / 'INPUT_MANIFEST.json')
        assert {Path(p).name: d for p, d in now['files'].items()} == {
            Path(p).name: d for p, d in old['files'].items()}, gate
        assert q.read(parent / 'RESULT.json')['passed']
        q.save(current / 'RESULT.json', dict(timestamp=q.now(), passed=True, same_source_reuse=True,
               manifest_sha256=q.sha(current / 'INPUT_MANIFEST.json'), parent=str(parent / 'RESULT.json'),
               parent_result_sha256=q.sha(parent / 'RESULT.json'), all_module_testbench_hashes_identical=True))
    print(dict(unchanged_gates_reused=list(parents)), flush=True)


def address_audit():
    rows, _, _ = repair.old.plan.tables()
    audit = q.read(repair.OUT / 'DESCRIPTOR_AUDIT.json')
    source_groups = {(r['op'], r['source']): r['groups'] for r in audit['sources']}
    checks, views, escaped_matches = 0, 0, 0
    for row in rows:
        op, pixels = row['op'], row['src_h'] * row['src_w']
        spans = []
        for s in range(4):
            sg = source_groups.get((op, s), 0)
            if sg:
                spans.append((s, row[f'source_base_{s}'], sg,
                              row[f'source_offset_{s}'], row[f'source_count_{s}']))
        for s, base, sg, off, count in spans:
            views += 1
            for pixel in range(pixels):
                for group in range(off, off + count):
                    # Forward address uses the independently indexed tensor coordinate.
                    addr = base + (((pixel // 16) * sg + group) * 16 + pixel % 16) * 16
                    matches = []
                    prior = 0
                    for t, other_base, other_sg, other_off, other_count in spans:
                        if other_base <= addr < other_base + pixels * other_sg * 16:
                            delta = addr - other_base
                            g = (delta // 256) % other_sg
                            if other_off <= g < other_off + other_count:
                                p = (delta // (other_sg * 256)) * 16 + (delta % 256) // 16
                                matches.append((t, p, prior + g - other_off))
                        elif addr >= other_base:
                            escaped_matches += 1
                        prior += other_count
                    expected_group = sum(v[4] for v in spans if v[0] < s) + group - off
                    assert matches == [(s, pixel, expected_group)], (op, s, addr, matches)
                    checks += 1
    result = dict(timestamp=q.now(), passed=True, views=views, address_checks=checks,
                  out_of_tensor_lower_bound_matches_excluded=escaped_matches,
                  descriptor_audit_sha256=q.sha(repair.OUT / 'DESCRIPTOR_AUDIT.json'))
    q.save(repair.OUT / 'SOFTWARE_ADDRESS_AUDIT.json', result)
    print(result, flush=True)


def prepare():
    for gate in ['producer', 'raster_mirror', 'activation', 'raster_reader', 'shared', 'residual']:
        assert q.read(repair.OUT / 'local' / gate / 'RESULT.json')['passed'], gate
    assert q.read(repair.OUT / 'SOFTWARE_ADDRESS_AUDIT.json')['passed']
    combined.EXTRA_PROVENANCE['software_address_audit.json'] = repair.OUT / 'SOFTWARE_ADDRESS_AUDIT.json'
    combined.prepare()


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['reuse', 'address_audit', 'prepare_synth', 'synth_local',
                                         'prepare', 'full', 'synth', 'verify'])
    parser.add_argument('--module', default='residual')
    args = parser.parse_args()
    configure()
    if args.action == 'synth_local':
        previous.synth_local(args.module)
    elif args.action == 'prepare_synth':
        previous.prepare_synth()
    elif args.action in ['full', 'synth', 'verify']:
        getattr(combined, args.action)()
    else:
        globals()[args.action]()
