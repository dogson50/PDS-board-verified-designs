"""Nonrecursive WSL whitelist: ended native r1/r2 objects, never source or DB."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess


def sha(path):
    value = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1048576), b''):
            value.update(block)
    return value.hexdigest()


def verify():
    if os.name != 'posix':
        raise RuntimeError('WSL qualification paths required')
    evidence = Path(__file__).resolve().parents[2] / 'evidence'
    before = json.loads((evidence / 'EXPERIMENT_CLEANUP_PREREMOVAL_20261030_VISION_NATIVE.json').read_text())
    report = json.loads((evidence / 'EXPERIMENT_CLEANUP_REPORT_20261030_VISION_NATIVE.json').read_text())
    planned = [(r['path'], r['bytes'], r['sha256']) for r in before['files']]
    actual = [(r['path'], r['bytes'], r['sha256']) for r in report['files']]
    if planned != actual or len(actual) != report['removed_files'] or not all(r['removed'] for r in report['files']):
        raise RuntimeError('cleanup list/count mismatch')
    if sum(r['bytes'] for r in report['files']) != report['removed_bytes'] or sum(r['allocated_bytes'] for r in report['files']) != report['removed_allocated_bytes']:
        raise RuntimeError('cleanup byte totals mismatch')
    if any(Path(p).exists() for p, _, _ in actual):
        raise RuntimeError('removed path present again; do not delete')
    retained = {**report['retained_sha256'], **report['retained_qualification_sha256']}
    for p, digest in retained.items():
        if sha(Path(p)) != digest:
            raise RuntimeError('retained evidence changed: ' + p)
    result = {'status': 'PASS_READONLY_POST_CLEANUP_AUDIT_NO_NEW_DELETION', 'removed_files': len(actual),
        'removed_logical_bytes': report['removed_bytes'], 'removed_allocated_bytes': report['removed_allocated_bytes'],
        'retained_files_rehashed': len(retained), 'report_sha256': sha(evidence / 'EXPERIMENT_CLEANUP_REPORT_20261030_VISION_NATIVE.json'),
        'preremoval_sha256': sha(evidence / 'EXPERIMENT_CLEANUP_PREREMOVAL_20261030_VISION_NATIVE.json'),
        'windows_released_bytes': None, 'limits': 'Observed ext4 free-space is not a VHDX shrink. Current native r3 and every PDS database are retained.'}
    (evidence / 'EXPERIMENT_CLEANUP_AUDIT_20261030_VISION_NATIVE.json').write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result))


def main(execute, commit):
    if os.name != 'posix' or not re.fullmatch('[0-9a-f]{40}', commit):
        raise RuntimeError('WSL and full Windows Git commit required')
    repo = Path(__file__).resolve().parents[2]
    root = Path('/mnt/a/PDS-D750-p125-c10-integration-20261028/experiments/vision_native_r1')
    targets = [Path('/tmp/c10-vision-native-r%d-obj' % i) for i in [1, 2]]
    process = subprocess.check_output(['ps', '-eo', 'pid,args'], text=True)
    evidence = repo / 'evidence'
    report = evidence / 'EXPERIMENT_CLEANUP_REPORT_20261030_VISION_NATIVE.json'
    journal = evidence / 'EXPERIMENT_CLEANUP_PREREMOVAL_20261030_VISION_NATIVE.json'
    if report.exists() or journal.exists():
        raise RuntimeError('cleanup journal already exists')
    retained, rows, qualifications = {}, [], {}
    for index, target in zip([1, 2], targets):
        if not target.is_dir() or target.resolve().parent != Path('/tmp') or str(target) in process:
            raise RuntimeError('target absent, escaped or active')
        for parent in [target, *target.parents]:
            if parent.is_symlink():
                raise RuntimeError('symlink ancestor')
        for name in ['compile.json', 'compile.log', 'INPUTS.json', 'COMPILED.json']:
            p = root / ('native_r%d' % index) / name
            qualifications[str(p)] = sha(p)
        if index == 2:
            p = root / 'native_r2/simulate_fault0.json'
            failure = json.loads(p.read_text())
            if failure['exit_code'] != 1:
                raise RuntimeError('r2 failure evidence not frozen')
            qualifications[str(p)] = sha(p)
            p = root / 'native_r2/simulate_fault0.log'
            if 'read-before-producer addr=67109296' not in p.read_text(errors='replace'):
                raise RuntimeError('r2 first failure missing')
            qualifications[str(p)] = sha(p)
        for p in sorted(target.iterdir()):
            info = p.lstat()
            if not stat.S_ISREG(info.st_mode):
                raise RuntimeError('nonregular child, no traversal permitted')
            if p.suffix in ['.o', '.d']:
                rows.append({'path': str(p), 'bytes': info.st_size, 'allocated_bytes': info.st_blocks * 512,
                    'sha256': sha(p), 'removed': False})
            else:
                retained[str(p)] = sha(p)
    data = {'status': 'AUDITED_NOT_REMOVED', 'commit_before_cleanup': commit, 'targets': list(map(str, targets)),
        'scope': 'Only ended native r1/r2 direct-child .o/.d, no recursive traversal. r1 compiled harness clock was corrected before any run; r2 first physical-padding failure and two negative passes retained.',
        'planned_files': len(rows), 'planned_bytes': sum(r['bytes'] for r in rows),
        'planned_allocated_bytes': sum(r['allocated_bytes'] for r in rows), 'files': rows,
        'retained_sha256': retained, 'retained_qualification_sha256': qualifications,
        'protected': 'native r3 and current PDS databases; all executables/generated sources/libraries, old success/failure, V1/CPU175/main/upstream/Golden/Git/Codex untouched',
        'reproduce': 'Exact retained native_r1/compile.json and native_r2/compile.json command, with immutable source snapshot and retained generated makefiles.',
        'windows_volume_reclaimed_bytes': None, 'windows_limit': 'ext4 free-space is not Windows VHDX shrink; concurrent PDS output means Windows volume net change is not attributed to cleanup'}
    if not execute:
        print(json.dumps({k: data[k] for k in ['status', 'planned_files', 'planned_bytes']}))
        return
    fs = os.statvfs('/tmp')
    data['ext4_free_before'] = fs.f_bavail * fs.f_frsize
    journal.write_text(json.dumps(data, indent=2) + '\n')
    for row in rows:
        p = Path(row['path'])
        if p.resolve().parent not in targets or sha(p) != row['sha256']:
            raise RuntimeError('deletion target changed')
        p.unlink()
        row['removed'] = not p.exists()
        if not row['removed']:
            raise RuntimeError('deletion not confirmed')
    for p, digest in {**retained, **qualifications}.items():
        if sha(Path(p)) != digest:
            raise RuntimeError('protected evidence/source changed')
    fs = os.statvfs('/tmp')
    data.update(status='PASS_WHITELIST_COUNTS_BYTES_ABSENCE_RETAINED_SHA', removed_files=sum(r['removed'] for r in rows),
        removed_bytes=sum(r['bytes'] for r in rows if r['removed']), removed_allocated_bytes=sum(r['allocated_bytes'] for r in rows if r['removed']),
        ext4_free_after=fs.f_bavail * fs.f_frsize)
    if data['removed_files'] != data['planned_files'] or data['removed_bytes'] != data['planned_bytes']:
        raise RuntimeError('cleanup totals mismatch')
    report.write_text(json.dumps(data, indent=2) + '\n')
    print(json.dumps({k: data[k] for k in ['status', 'removed_files', 'removed_bytes', 'removed_allocated_bytes', 'ext4_free_before', 'ext4_free_after']}))


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--execute', action='store_true')
    p.add_argument('--verify', action='store_true')
    p.add_argument('--source-commit')
    args = p.parse_args()
    if args.verify:
        if args.execute:
            raise RuntimeError('verify cannot delete')
        verify()
    else:
        main(args.execute, args.source_commit or '')
