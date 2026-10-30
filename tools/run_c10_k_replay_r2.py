"""Synthesis-compatible tile coordinates; preserve all first-revision evidence."""
import argparse
import run_c10_k_replay as run


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage',choices=['prepare','directed','verilator-cpp','synth','frontends',
                                      'full74-prepare','full74-compile','full74-run','full74-archive'])
    args=parser.parse_args()
    run.OUT=run.EXP/'k_replay_r1/compute_r2'
    run.EVIDENCE=run.EVIDENCE/'r2'
    if args.stage.startswith('full74-'):
        import run_c10_k_replay_full74 as full
        stage=args.stage.split('-',1)[1]
        full.prepare() if stage=='prepare' else full.archive_failure() if stage=='archive' else full.execute(stage)
    else:
        {'prepare':run.prepare,'directed':run.directed,'verilator-cpp':run.verilator_cpp,
         'synth':run.synth,'frontends':run.frontends}[args.stage]()
