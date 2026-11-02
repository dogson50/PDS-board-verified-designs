"""Archive the bounded V1/RC2 board session; no hardware or network access."""
from datetime import datetime
import hashlib
import json
from pathlib import Path
import shutil


REPO = Path(__file__).resolve().parents[2]
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
SESSION = BASE / 'board_morning_20261102'
TRANSPORT = BASE / 'board_health_20261102'
OUT = REPO / 'evidence/C10_RC2_BOARD_SMOKE_20261102'


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def main():
    assert not OUT.exists(), 'Refuse to overwrite any session evidence'
    OUT.mkdir()
    archived = []

    def copy(source, relative):
        source, target = Path(source), OUT / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
        assert sha(source) == sha(target)
        archived.append(dict(file=relative, source=str(source), bytes=target.stat().st_size,
                             sha256=sha(target)))

    for name in ['morning_preflight_0936', 'morning_package_0937', 'morning_v1_health_r1',
                 'morning_postcheck_r1', 'morning_rc2_smoke_r1', 'morning_rc2_postcheck_r1']:
        folder = TRANSPORT / name
        row = read(folder / 'TRANSPORT.json')
        assert row['exit_code'] == 0 and row['status'] == 'FINISHED'
        assert sha(row['source']) == row['source_sha256']
        for file in ['stdout', 'stderr']:
            assert sha(folder / file) == row[file + '_sha256']
        for file in ['TRANSPORT.json', 'stdout', 'stderr']:
            copy(folder / file, 'raw/transport/' + name + '/' + file)
        copy(row['source'], 'raw/control/' + Path(row['source']).name)

    for label, postname in [('v1', 'morning_postcheck_r1'), ('rc2', 'morning_rc2_postcheck_r1')]:
        post = read(TRANSPORT / postname / 'stdout')
        assert post['byte_lock'] == 'FREE_AT_POSTCHECK_PROBE_RELEASED_FILE_UNCHANGED'
        assert post['config_service_active'] is False
        for row in post['files']:
            source = SESSION / ('remote_' + label) / row['path']
            assert source.stat().st_size == row['bytes'] and sha(source) == row['sha256']
            copy(source, 'raw/' + label + '/' + row['path'])

    result = dict(status='PASS_ORIGINAL_BOARD_EVIDENCE_ARCHIVED_SHA_IDENTICAL',
                  recorded_at=datetime.now().astimezone().isoformat(), files=archived,
                  network_or_board_actions=0, originals_retained=True)
    (OUT / 'RAW_INDEX.json').write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(dict(status=result['status'], files=len(archived), output=str(OUT))))


if __name__ == '__main__':
    main()
