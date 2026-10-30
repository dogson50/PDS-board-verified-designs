"""Audit and remove only ended r1/r2 direct-child WSL compiler objects."""
import argparse
import json
import os
from pathlib import Path
import stat
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'vision_native'))
from cleanup import sha


def verify_report():
    repo = Path(__file__).resolve().parents[2]
    report = repo / 'evidence/EXPERIMENT_CLEANUP_REPORT_20261030_VISION_CLOSURE.json'
    data = json.loads(report.read_text())
    rows = data['files']
    if (len(rows) != data['removed_files'] or
            sum(r['bytes'] for r in rows) != data['removed_bytes'] or
            sum(r['allocated_bytes'] for r in rows) != data['removed_allocated_bytes'] or
            any(not r['removed'] or Path(r['path']).exists() for r in rows)):
        raise RuntimeError('cleanup accounting or absence changed')
    if data['ext4_free_after'] - data['ext4_free_before'] != data['removed_allocated_bytes']:
        raise RuntimeError('recorded ext4 release accounting mismatch')
    retained = {**data['retained_sha256'], **data['retained_qualification_sha256']}
    for path, digest in retained.items():
        if sha(Path(path)) != digest:
            raise RuntimeError('retained evidence changed: ' + path)
    print(json.dumps({'status': 'PASS_READ_ONLY_CLEANUP_REAUDIT',
        'removed_files': len(rows), 'logical_bytes': data['removed_bytes'],
        'allocated_bytes': data['removed_allocated_bytes'],
        'retained_sha256_count': len(retained), 'new_deletions': 0}))


def main(execute, commit):
    if os.name != 'posix':
        raise RuntimeError('WSL filesystem accounting required')
    repo = Path(__file__).resolve().parents[2]
    external = Path('/mnt/a/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1')
    evidence = repo / 'evidence'
    journal = evidence / 'EXPERIMENT_CLEANUP_PREREMOVAL_20261030_VISION_CLOSURE.json'
    report = evidence / 'EXPERIMENT_CLEANUP_REPORT_20261030_VISION_CLOSURE.json'
    if journal.exists() or report.exists():
        raise RuntimeError('immutable cleanup already recorded')
    process = subprocess.check_output(['ps', '-eo', 'pid,args'], text=True)
    rows, retained, qualifications = [], {}, {}
    targets = [Path('/tmp/c10-closure-cpu-native-r%d-obj' % i) for i in [1, 2]]
    for i, target in zip([1, 2], targets):
        if not target.is_dir() or target.resolve() != target or target.parent != Path('/tmp') or str(target) in process:
            raise RuntimeError('active, linked or missing build target')
        run = external / ('cpu_native_r%d' % i)
        failure = run / ('mode0_r2' if i == 1 else 'mode0') / 'execute.json'
        result = json.loads(failure.read_text())
        if result['exit_code'] != 15:
            raise RuntimeError('terminated failure qualification missing')
        for path in run.rglob('*'):
            if path.is_symlink():
                raise RuntimeError('linked failure evidence')
            if path.is_file():
                qualifications[str(path)] = sha(path)
        for path in sorted(target.iterdir()):
            info = path.lstat()
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                raise RuntimeError('nonregular or shared object; do not traverse')
            if path.suffix in ['.o', '.d']:
                rows.append({'path':str(path),'bytes':info.st_size,'allocated_bytes':info.st_blocks*512,'sha256':sha(path),'removed':False})
            else:
                retained[str(path)] = sha(path)
    # Check actual open handles as well as command lines before any unlink.
    for directory in Path('/proc').iterdir():
        if directory.name.isdigit():
            try:
                for fd in (directory / 'fd').iterdir():
                    try:
                        name = fd.resolve(strict=True)
                    except (OSError, RuntimeError):
                        continue
                    if any(name == target or target in name.parents for target in targets):
                        raise RuntimeError('open descriptor owns cleanup target: ' + str(fd))
            except (PermissionError, FileNotFoundError, ProcessLookupError):
                continue
    if len(commit)!=40 or any(v not in '0123456789abcdef' for v in commit):
        raise RuntimeError('full Windows Git commit required')
    data={'status':'AUDITED_NOT_REMOVED','source_commit':commit,'targets':list(map(str,targets)),
        'files':rows,'retained_sha256':retained,'retained_qualification_sha256':qualifications,
        'planned_files':len(rows),'planned_bytes':sum(r['bytes'] for r in rows),
        'planned_allocated_bytes':sum(r['allocated_bytes'] for r in rows),
        'scope':'Only ended CPU-native r1/r2 direct .o/.d. Keep binaries, ALL.a, generated source, makefiles, source/log/command failure evidence. No recursive deletion.',
        'protected':'Current r3/SD candidate/PDS, V1,CPU175,Git/Codex,Golden and original Route untouched',
        'windows_freed_bytes':None,'reproduce':'Retained cpu_native_r1/build.json and cpu_native_r2/build.json commands and exact PREPARED source hashes'}
    if not execute:
        print(json.dumps({k:data[k] for k in ['status','planned_files','planned_bytes','planned_allocated_bytes']}))
        return
    fs=os.statvfs('/tmp');data['ext4_free_before']=fs.f_bavail*fs.f_frsize
    journal.write_text(json.dumps(data,indent=2)+'\n')
    for row in rows:
        path=Path(row['path'])
        if path.parent not in targets or path.resolve()!=path or sha(path)!=row['sha256']:
            raise RuntimeError('whitelist changed before deletion')
        path.unlink();row['removed']=not path.exists()
    for path,digest in {**retained,**qualifications}.items():
        if sha(Path(path))!=digest:
            raise RuntimeError('retained artifact changed')
    data.update(status='PASS_WHITELIST_ABSENCE_COUNTS_BYTES_SHA',removed_files=sum(r['removed'] for r in rows),
        removed_bytes=sum(r['bytes'] for r in rows if r['removed']),removed_allocated_bytes=sum(r['allocated_bytes'] for r in rows if r['removed']))
    fs=os.statvfs('/tmp');data['ext4_free_after']=fs.f_bavail*fs.f_frsize
    if data['removed_files']!=data['planned_files'] or data['removed_bytes']!=data['planned_bytes'] or any(Path(r['path']).exists() for r in rows):
        raise RuntimeError('cleanup accounting/absence mismatch')
    report.write_text(json.dumps(data,indent=2)+'\n')
    print(json.dumps({k:data[k] for k in ['status','removed_files','removed_bytes','removed_allocated_bytes','ext4_free_before','ext4_free_after']}))


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--execute',action='store_true');p.add_argument('--source-commit')
    p.add_argument('--verify-only', action='store_true')
    a=p.parse_args()
    if a.verify_only:
        if a.execute:
            p.error('read-only verification cannot delete')
        verify_report()
    else:
        if not a.source_commit:
            p.error('--source-commit is required for a cleanup plan')
        main(a.execute,a.source_commit)
