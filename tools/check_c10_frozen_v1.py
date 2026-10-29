"""Verify frozen V1 Git inputs and local artifacts from the active C10 worktree."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess


REPO = Path(__file__).resolve().parents[1]
DESIGN = Path('designs/v0.6.0-d750-175-camera-touch-integration')
ARTIFACTS = DESIGN / 'artifacts/soc125_field_accepted_20261023'
REF = 'feat/d750-soc125-host-yunet-v1'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', type=Path, required=True)
    args = ap.parse_args()
    accepted = json.loads((REPO / ARTIFACTS / 'ACCEPTED_MANIFEST.json').read_text(encoding='utf-8-sig'))
    manifest_path = DESIGN / 'evidence/soc125_hdmi180_20261023/INPUT_MANIFEST.json'
    manifest_bytes = (REPO / manifest_path).read_bytes()
    if digest(manifest_bytes) != accepted['input_manifest_sha256']:
        raise RuntimeError('accepted manifest changed')
    expected = {(DESIGN / 'project' / name).as_posix(): row['source_sha256']
                for name, row in json.loads(manifest_bytes)['files'].items()}
    local = {}
    for name, row in accepted['artifacts'].items():
        relative = ARTIFACTS / name
        data = (REPO / relative).read_bytes()
        if digest(data) != row['sha256'] or len(data) != row['bytes']:
            raise RuntimeError('local frozen artifact changed: ' + name)
        local[name] = {'bytes': len(data), 'sha256': digest(data)}
        expected[relative.as_posix()] = row['sha256']
    expected[manifest_path.as_posix()] = accepted['input_manifest_sha256']
    request = ''.join(REF + ':' + path + '\n' for path in expected).encode('utf-8')
    data = subprocess.check_output(['git', 'cat-file', '--batch'], input=request, cwd=REPO)
    offset = 0
    for name, wanted in expected.items():
        end = data.index(b'\n', offset)
        header = data[offset:end].split()
        if len(header) != 3 or header[1] != b'blob':
            raise RuntimeError('missing frozen Git blob: ' + name)
        size = int(header[2])
        if digest(data[end + 1:end + 1 + size]) != wanted:
            raise RuntimeError('frozen Git blob changed: ' + name)
        offset = end + size + 2
    record = {'scope': 'FROZEN_V1_GIT_AND_ARTIFACT_BYTES_ONLY_NO_BOARD_ACCESS',
              'status': 'PASS', 'git_ref': REF,
              'git_commit': subprocess.check_output(['git', 'rev-parse', REF], cwd=REPO, text=True).strip(),
              'git_blobs_checked': len(expected), 'artifacts': local,
              'uart_loader_baud': 921600, 'hardware_accessed': False,
              'active_c10_source_tree_compared_to_v1': False,
              'note': 'C10 active RTL intentionally differs. The historical handoff tool also checks active sources and is not a frozen-branch-only check.'}
    args.out.write_text(json.dumps(record, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(record, indent=2))


if __name__ == '__main__':
    main()
