"""Report real timing of the matched IRQ implementation, without a physical flow."""
import argparse
import re
import run as c
import implementation as imp
import scf_entry as se
import timing


def report(stage, corrected=False):
    imp.no_other_heavy();c.verify()
    folder=se.FOLDER
    tag=stage+('_corrected' if corrected else '')
    target=folder/(tag+'_timing')
    target.mkdir(exist_ok=False)
    suffix='_route' if stage=='route' else '_pnr'
    files=list((folder/'prj_tasks/pnr_1/place_route').glob('*'+suffix+'.adf'))
    if len(files)!=1:raise RuntimeError('missing/ambiguous actual physical DB '+str(files))
    protected={str(p):c.sha(p) for p in files+[se.PROJECT]}
    script=target/'report.tcl'
    script.write_text('open_project {'+se.PROJECT.as_posix()+'}\nset_option max_threads 8\n'+
        'open_design -action '+stage+'\n'+
        (''.join('source {'+(c.REPO/'experiments/vision_closure'/p).as_posix()+'}\n' for p in ['cdc_boundaries.fdc','irq_boundary.fdc']) if corrected else '')+
        'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\n'+
        'puts "CLOSURE_MATCHED_REAL_STA_COMPLETE"\nexit\n')
    result=c.step(target,'report',[c.PDS,'-file',script],420)
    log=(target/'report.log').read_text(errors='replace')
    errors=[s for s in log.splitlines() if s.startswith(('E:','C:')) and 'STA-3009: The clock clk_25M is not connected' not in s]
    for path,digest in protected.items():
        if c.sha(path)!=digest:raise RuntimeError('STA mutated physical input')
    row={'status':'REPORT_COMPLETE' if result['exit_code']==0 and not errors and 'CLOSURE_MATCHED_REAL_STA_COMPLETE' in log else 'FAIL_REPORT',
        'step':result,'blocking_diagnostics':errors,'protected_unchanged':protected,
        'source_constraints_explicit':corrected,'script_sha256':c.sha(script)}
    c.write(c.EVIDENCE/('MATCHED_'+tag.upper()+'_STA_STEP.json'),row)
    if row['status']!='REPORT_COMPLETE':raise RuntimeError('first real STA report failure')
    timing.extract(folder,stage,c.EVIDENCE/('MATCHED_'+tag.upper()+'_TIMING.json'))
    c.verify()


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('stage',choices=['route','route_optimize']);p.add_argument('--corrected',action='store_true')
    a=p.parse_args();report(a.stage,a.corrected)
