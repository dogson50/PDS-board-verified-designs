"""I07R2 preserves the failed I07 preparation and gives batch evidence a unique name."""
import argparse
from pathlib import Path
import shutil

import dma_qos_optimize as q
import resource_goal31_combined as base
import resource_goal31_combined_reader as original
import resource_goal31_reader_keep as reader
import resource_goal31_window as goal

BATCH = goal.OUT/'I07R2_READER_BATCH_RESULT.json'


def configure():
    original.configure()
    assert q.sha(BATCH) == q.sha(reader.OUT/'RESULT.json')
    base.EXTRA_PROVENANCE = [p for p in base.EXTRA_PROVENANCE if p != reader.OUT/'RESULT.json']
    base.EXTRA_PROVENANCE += [Path(original.__file__), BATCH]
    assert len({p.name for p in base.EXTRA_PROVENANCE}) == len(base.EXTRA_PROVENANCE)
    base.OUT = goal.OUT/'I07R2_READER_COMBINED'
    base.SIM = q.P125/'analysis/RESOURCE_R31_I07R2'
    base.EP = base.ROOT/'I07R2/endpoint'
    base.TAG = 'I07R2'
    base.__file__ = __file__


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare', 'local', 'linux_local', 'synth',
                                          'collect', 'full', 'review', 'queue'])
    parser.add_argument('--queued-action', choices=['local', 'synth', 'full'], default='synth')
    args = parser.parse_args()
    if args.action == 'prepare':
        assert not BATCH.exists()
        shutil.copyfile(reader.OUT/'RESULT.json', BATCH)
    configure()
    if args.action == 'prepare':
        base.prepare('pointer+count_width+data_ports', 'pixels')
    elif args.action == 'queue':
        base.queue(args.queued_action)
    else:
        getattr(base, args.action)()
