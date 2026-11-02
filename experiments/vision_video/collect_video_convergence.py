"""Archive small evidence and index large external artifacts without board access."""
import argparse
from datetime import datetime
import shutil
import json
from pathlib import Path
import video_diag_impl as b


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage')
    stage=parser.parse_args().stage
    root=b.EVIDENCE / 'raw'
    root.mkdir(parents=True, exist_ok=True)
    archived=[]
    for attempt in [9,10]:
        folder=b.d.BASE / ('video_diag_r'+str(attempt))
        for name in ['RESULT.json','tb_video_diag.log','tb_video_diag_cdc.log','DECODED.json','boundary_transactions.csv']:
            origin=folder/name
            if not origin.exists():continue
            dest=root/('r'+str(attempt)+'_'+name)
            if dest.exists() and b.c.sha(dest)!=b.c.sha(origin):
                raise RuntimeError('never overwrite changed evidence: '+str(dest))
            if not dest.exists():shutil.copy2(origin,dest)
            archived.append(dict(path=str(dest.relative_to(b.EVIDENCE)),origin=str(origin),sha256=b.c.sha(dest)))
    external=[]
    for path in b.OUT.rglob('*'):
        if path.is_file() and path.suffix in ['.json','.adf','.vm','.snr','.cgs','.ror','.prt','.plr','.fdc','.scf','.tcl','.sbit','.db']:
            external.append(dict(path=str(path),bytes=path.stat().st_size,sha256=b.c.sha(path)))
    b.c.write(b.EVIDENCE/('INDEX_'+stage+'.json'),dict(archived=archived,external_preserved=external))
    b.configure()
    b.rc.check_locked()
    progress=b.c.read(b.d.REPO/'evidence/ACTIVE_PROGRESS.json')
    row=b.c.read(b.OUT/'RESULT.json')
    repair=b.OUT/'timing_repair_r1/RESULT.json'
    repair_row=b.c.read(repair) if repair.exists() else None
    live_status=repair_row['status'] if repair_row else row['status']
    progress['updated_at']=datetime.now().astimezone().isoformat()
    progress['phase']='RC2_VIDEO_CONVERGENCE_'+live_status
    progress['current_authorization']=dict(
        scope='Continuous real720p video convergence: directed boundary test,one isolated Seed5/decon1 diagnostic implementation and ownSTA/bitgen; no unrelated work',
        old_goal_cancelled=True,status=live_status,experiment=str(repair.parent if repair_row else b.OUT),
        evidence=str(b.EVIDENCE.relative_to(b.d.REPO)),board_programming_authorized=False,
        final_gate='REAL720P_ETHERNET_DDR_CLEAN_W0_COMMIT_COMPLETE_R0_VISIBLE_HDMI_COLORBARS',
        active_run=live_status if live_status.startswith('RUNNING_') else None,
        hardware_changes_require='New explicit volatile diagnostic configuration authorization; true exclusive lock, noFlashSD, nopeerinterference',
        legacy_reference='45498ee:evidence/ACTIVE_PROGRESS.json preserves historical authorization/status fields')
    report=b.OUT/'explicit_sta_routed_names/report.json'
    if report.exists() and b.c.read(report)['status']=='RUNNING':
        progress['current_authorization']['active_run']='STA'
    progress['current_status_rules']='Latest current_authorization overrides historical stages. FrozenRC2/V1 realBootUARTDDR and greenOSD PASS retained; complete720p video remainsFAIL/unqualified. No new boardconfiguration without permission. Prior SD/model/NPU/IO results keep original scope.'
    progress['next_action']=('Request one new diagnostic SRAM configuration authorization, then hold original exclusive lock for one complete720p frame, snapshots and first coldDDR scan; real visibleHDMI still required.'
        if live_status=='READY_FOR_AUTHORIZED_BOARD_DIAGNOSIS' else
        'Finish own diagnostic Route/STA/Boot/pin/SHA/bitgen/package gates, then request one volatile configuration and single-frame720p diagnosis; never call localPASS overall completion.')
    progress['current_blockers']=([] if live_status=='READY_FOR_AUTHORIZED_BOARD_DIAGNOSIS' else
        ['Diagnostic offline qualification not yet complete: '+live_status]) + [
        'Real board firstfault and complete720p display unqualified; new diagnostic SRAM configuration requires explicit permission']
    b.c.write(b.d.REPO/'evidence/ACTIVE_PROGRESS.json',progress)
    manifest=b.OUT/'MANIFEST.json'
    locked=b.c.read(manifest)
    b.c.write(b.EVIDENCE/'MANIFEST.json',dict(path=str(manifest),sha256=b.c.sha(manifest),
        design_inputs=len(locked['inputs']),protected_files=len(locked['protected']),
        diagnostic_test=locked['diagnostic_test'],budgets=locked['budgets']))
    print('EVIDENCE_INDEXED',stage,len(archived),len(external),flush=True)


if __name__=='__main__':main()
