"""Archive small evidence and index large external artifacts without board access."""
import argparse
from datetime import datetime
import shutil
import json
import re
import subprocess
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
    progress['updated_at']=datetime.now().astimezone().isoformat()
    progress['phase']='RC2_VIDEO_CONVERGENCE_'+row['status']
    progress['current_authorization'].update(status=row['status'],experiment=str(b.OUT),
        evidence=str(b.EVIDENCE.relative_to(b.d.REPO)),
        active_run=row['status'] if row['status'].startswith('RUNNING_') else None)
    # Keep the compact historical records byte-for-byte in their existing layout.
    original=subprocess.check_output(['git','show','HEAD:evidence/ACTIVE_PROGRESS.json'],cwd=b.d.REPO).decode('utf-8')
    previous=json.loads(original)
    changing={'phase','updated_at','current_authorization'}
    if any(progress[k]!=v for k,v in previous.items() if k not in changing):
        raise RuntimeError('unrelated progress data changed; preserve for review')
    for key in ['phase','updated_at']:
        original=re.sub(r'^  "'+key+r'":.*$', '  "'+key+'": '+json.dumps(progress[key])+',',original,flags=re.M)
    original=re.sub(r'^  "current_authorization": \{.*?^  \},\n','',original,flags=re.M|re.S)
    insertion='  "current_authorization": '+json.dumps(progress['current_authorization'],ensure_ascii=False,indent=2).replace('\n','\n  ')+',\n'
    original=original.replace('  "phase":',insertion+'  "phase":',1)
    b.d.write(b.d.REPO/'evidence/ACTIVE_PROGRESS.json',original)
    manifest=b.OUT/'MANIFEST.json'
    locked=b.c.read(manifest)
    b.c.write(b.EVIDENCE/'MANIFEST.json',dict(path=str(manifest),sha256=b.c.sha(manifest),
        design_inputs=len(locked['inputs']),protected_files=len(locked['protected']),
        diagnostic_test=locked['diagnostic_test'],budgets=locked['budgets']))
    print('EVIDENCE_INDEXED',stage,len(archived),len(external),flush=True)


if __name__=='__main__':main()
