"""WSL-only, nonrecursive cleanup of archived failed r2 object files."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess


def digest(path):
    value=hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda:stream.read(1048576),b''):value.update(block)
    return value.hexdigest()


def main(execute, source_commit):
    if not re.fullmatch(r'[0-9a-f]{40}',source_commit):
        raise RuntimeError('full Windows Git commit required for this Windows worktree')
    repo=Path(__file__).resolve().parents[1]
    target=Path('/tmp/c10-full-model-cpu-20261030-r2-obj')
    if os.name!='posix' or not target.is_dir():raise RuntimeError('WSL exact target required')
    for parent in [target,*target.parents]:
        if parent.is_symlink():raise RuntimeError('linked cache ancestor '+str(parent))
    process=subprocess.check_output(['ps','-eo','pid,args'],text=True)
    if str(target) in process:raise RuntimeError('cache still referenced by a process')
    evidence=repo/'evidence/C10_FULL_MODEL_CPU_SD_20261030'
    archive=json.loads((evidence/'ARCHIVE.json').read_text())
    failure=evidence/'r2'
    for name,expected in archive['failed_harness_revisions']['r2']['sha256'].items():
        if digest(failure/name)!=expected:raise RuntimeError('failed evidence changed '+name)
    retained={str(p):digest(p) for p in target.iterdir()
              if p.is_file() and (p.suffix in ['.cpp','.h','.mk','.a'] or p.name=='sim')}
    rows=[]
    for path in sorted(target.iterdir()):
        if path.suffix not in ['.o','.d']:continue
        info=path.lstat()
        if not stat.S_ISREG(info.st_mode) or path.resolve().parent!=target:
            raise RuntimeError('cache is not a regular direct child '+str(path))
        rows.append({'path':str(path),'bytes':info.st_size,'allocated_bytes':info.st_blocks*512,
                     'sha256':digest(path),'removed':False})
    report=repo/'evidence/EXPERIMENT_CLEANUP_REPORT_20261030_FULL_MODEL.json'
    pre=repo/'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261030_FULL_MODEL.json'
    data={'status':'AUDITED_NOT_REMOVED','root':str(target),'files':rows,
          'planned_files':len(rows),'planned_bytes':sum(r['bytes'] for r in rows),
          'planned_allocated_bytes':sum(r['allocated_bytes'] for r in rows),
          'retained_sha256':retained,'source_commit':source_commit,
          'source_commit_provider':'Windows git rev-parse HEAD; Linux Git cannot resolve the Windows worktree gitdir',
          'evidence_archive_sha256':digest(evidence/'ARCHIVE.json'),
          'scope':'Only ended failed r2 direct-child.o/.d; no recursive delete, no symlink traversal.',
          'protected':'r3 qualified model, both accelerated windows, original dynamic library, all PDS/V1/CPU175/Golden/Git/Codex retained',
          'reproduce':'Use the exact command in evidence/C10_FULL_MODEL_CPU_SD_20261030/r2/compile.json with the retained external full_model_cpu_r2/sources.f and generated RTL. The current r3 runner does not reproduce the failed r2 budget literal.'}
    if not execute:print(json.dumps({k:data[k] for k in ['status','planned_files','planned_bytes']}));return
    if report.exists() or pre.exists():raise RuntimeError('immutable cleanup journal already exists')
    data['free_ext4_before']=os.statvfs(target).f_bavail*os.statvfs(target).f_frsize
    pre.write_text(json.dumps(data,indent=2)+'\n')
    for row in rows:
        path=Path(row['path'])
        if digest(path)!=row['sha256']:raise RuntimeError('cache changed '+str(path))
        path.unlink();row['removed']=True
        if path.exists():raise RuntimeError('deletion not confirmed')
    if any(digest(Path(p))!=value for p,value in retained.items()):
        raise RuntimeError('retained cache/source changed')
    data.update(status='PASS_WHITELIST_COUNTS_BYTES_ABSENCE_AND_RETAINED_SHA',
                removed_files=sum(r['removed'] for r in rows),
                removed_bytes=sum(r['bytes'] for r in rows if r['removed']),
                free_ext4_after=os.statvfs(target).f_bavail*os.statvfs(target).f_frsize)
    if data['removed_files']!=len(rows) or data['removed_bytes']!=data['planned_bytes']:
        raise RuntimeError('cleanup count/bytes mismatch')
    report.write_text(json.dumps(data,indent=2)+'\n')
    print(json.dumps({k:data[k] for k in ['status','removed_files','removed_bytes','free_ext4_before','free_ext4_after']}))


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--execute',action='store_true')
    p.add_argument('--source-commit',required=True)
    args=p.parse_args();main(args.execute,args.source_commit)
