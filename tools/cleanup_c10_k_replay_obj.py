"""Audit/remove only direct .o/.d children of two ended successful prototypes."""
import argparse
import json
import os
from pathlib import Path
import re
import stat
import subprocess

from cleanup_c10_full_model_obj import digest


def main(execute, source_commit):
    if os.name != 'posix' or not re.fullmatch(r'[0-9a-f]{40}', source_commit):
        raise RuntimeError('WSL and full Windows source commit required')
    repo = Path(__file__).resolve().parents[1]
    evidence = repo / 'evidence/C10_K_REPLAY_SCREEN_20261030/r2'
    proofs = [evidence / 'VERILATOR.json', evidence / 'FRONTENDS_DIRECTED.json']
    targets = [Path('/tmp/c10-k-replay-cpp-20261030-compute_r2-obj'),
               Path('/tmp/c10-k-replay-frontends-20261030-r3-obj')]
    for proof in proofs:
        if not json.loads(proof.read_text())['status'].startswith('PASS_'):
            raise RuntimeError('prototype not qualified ' + str(proof))
    process = subprocess.check_output(['ps', '-eo', 'pid,args'], text=True)
    retained, rows = {}, []
    for target in targets:
        if not target.is_dir() or str(target) in process:
            raise RuntimeError('missing/in-use exact cache ' + str(target))
        for parent in [target, *target.parents]:
            if parent.is_symlink():
                raise RuntimeError('linked cache ancestor ' + str(parent))
        for path in sorted(target.iterdir()):
            info = path.lstat()
            if not stat.S_ISREG(info.st_mode):
                raise RuntimeError('nonregular cache entry ' + str(path))
            if path.resolve().parent != target:
                raise RuntimeError('nonlocal cache entry ' + str(path))
            if path.suffix in ['.o', '.d']:
                rows.append({'path': str(path), 'bytes': info.st_size,
                             'allocated_bytes': info.st_blocks * 512,
                             'sha256': digest(path), 'removed': False})
            else:
                retained[str(path)] = digest(path)
        if not (target / 'sim').is_file() or not list(target.glob('*.a')):
            raise RuntimeError('preserved executable/library missing')
    prefix = repo / 'evidence'
    report = prefix / 'EXPERIMENT_CLEANUP_REPORT_20261030_K_REPLAY.json'
    pre = prefix / 'EXPERIMENT_CLEANUP_PREREMOVAL_20261030_K_REPLAY.json'
    data = {'status': 'AUDITED_NOT_REMOVED', 'roots': list(map(str, targets)),
            'source_commit': source_commit, 'files': rows, 'planned_files': len(rows),
            'planned_bytes': sum(r['bytes'] for r in rows),
            'planned_allocated_bytes': sum(r['allocated_bytes'] for r in rows),
            'retained_sha256': retained, 'proof_sha256': {str(p): digest(p) for p in proofs},
            'protected': 'Current Full74 and every failed SIGILL object, generated source, executable, archive, PDS database, V1/CPU175/Golden/Git/Codex remain untouched',
            'reproduction': 'Exact compile commands and source manifests in the two proof JSONs; retained sources/Makefiles/executables/archives are not deleted',
            'scope': 'Only two ended successful prototype direct-child.o/.d; no recursive delete or link traversal; ext4 delta is not a Windows VHDX reduction claim'}
    if not execute:
        print(json.dumps({k: data[k] for k in ['status', 'planned_files', 'planned_bytes']}))
        return
    if report.exists() or pre.exists():
        raise RuntimeError('immutable cleanup journal exists')
    data['free_ext4_before'] = os.statvfs('/tmp').f_bavail * os.statvfs('/tmp').f_frsize
    pre.write_text(json.dumps(data, indent=2) + '\n')
    for row in rows:
        path = Path(row['path'])
        if digest(path) != row['sha256']:
            raise RuntimeError('object changed ' + str(path))
        path.unlink()
        row['removed'] = True
        if path.exists():
            raise RuntimeError('deletion not confirmed ' + str(path))
    if any(digest(Path(p)) != expected for p, expected in retained.items()):
        raise RuntimeError('preserved input changed')
    data.update(status='PASS_WHITELIST_COUNTS_BYTES_ABSENCE_AND_RETAINED_SHA',
                removed_files=sum(r['removed'] for r in rows),
                removed_bytes=sum(r['bytes'] for r in rows if r['removed']),
                free_ext4_after=os.statvfs('/tmp').f_bavail * os.statvfs('/tmp').f_frsize)
    if data['removed_files'] != len(rows) or data['removed_bytes'] != data['planned_bytes']:
        raise RuntimeError('cleanup count/byte mismatch')
    report.write_text(json.dumps(data, indent=2) + '\n')
    print(json.dumps({k: data[k] for k in ['status', 'removed_files', 'removed_bytes',
                                          'free_ext4_before', 'free_ext4_after']}))


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--execute', action='store_true')
    p.add_argument('--source-commit', required=True)
    args = p.parse_args()
    main(args.execute, args.source_commit)
