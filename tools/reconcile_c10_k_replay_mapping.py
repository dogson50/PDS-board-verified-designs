"""Correct attribute-prefixed primitive accounting without rerunning PDS."""
import json
from pathlib import Path
import shutil

import run_c10_k_replay as run
from run_c10_boot_placement import read,sha,write,REPO


def main():
    out=run.EXP/'k_replay_r1/compute_r2'
    path=out/'SYNTHESIS.json';old=read(path)
    if old['status']!='FAIL_NETLIST_RESOURCE_ACCOUNTING':raise RuntimeError('not the expected parser failure')
    vm=Path(old['netlist']['path']);log=out/'module_synth/pds.log'
    if sha(vm)!=old['netlist']['sha256'] or sha(log)!=old['run']['log_sha256']:
        raise RuntimeError('original synthesis changed')
    mapping=run.mapped_counts(vm,'c10_k_replay_compute')
    ff=sum(v for k,v in mapping['expanded_primitives'].items() if k.startswith('GTP_DFF'))
    resources=old['resources']
    if ff!=resources['ff'] or mapping['apm']!=resources['apm'] or mapping['drm']!=resources['drm']:
        raise RuntimeError('mapped/SNR primitive totals still disagree')
    if 'Process "Synthesize" done.' not in log.read_text(errors='replace'):
        raise RuntimeError('PDS did not complete')
    original=out/'SYNTHESIS_INITIAL_ACCOUNTING_FAILURE.json'
    if original.exists():raise RuntimeError('immutable reconciliation already exists')
    shutil.copy2(path,original)
    gain=resources['drm']==0 and resources['apm']<=260 and ff<=old['baseline']['ff']-20000 and resources['lut']<=old['baseline']['lut']*1.05
    new=dict(old,status='PASS_MODULE_MAPPING_ONLY_FRONTEND_FULL74_PENDING' if gain else 'REJECT_MODULE_MAPPING',
             complete=True,mapped_hierarchy=mapping,mapped_registers=ff,
             accounting_correction={'original_sha256':sha(original),'reason':'Original parser missed attribute-prefixed primitives:20 RAM address FF plus LUT/LUTRAM primitives. Same VM/log, no PDS rerun.',
                                    'reconciler_sha256':sha(Path(__file__))})
    evidence=REPO/'evidence/C10_K_REPLAY_SCREEN_20261030/r2'
    shutil.copy2(original,evidence/original.name)
    write(path,new);write(evidence/'SYNTHESIS.json',new)
    run.step(out/'module_synth','timing_extract',['py','-3',REPO/'tools/summarize_c10_synthesis_timing.py',
             '--report',out/'module_synth/prj_tasks/syn_1/synthesize/c10_k_replay_compute.snr',
             '--out',evidence/'MODULE_TIMING.json'],30)
    print(json.dumps({'status':new['status'],'resources':resources,'deltas':new['deltas'],'mapped_apm_ff_drm':[mapping['apm'],ff,mapping['drm']]}))


if __name__=='__main__':main()
