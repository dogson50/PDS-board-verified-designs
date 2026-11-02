"""Recheck real snapshots and byte-exact remote artifacts; never opens hardware."""
from datetime import datetime
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

import video_three_frame as v

REPO = Path(__file__).resolve().parents[2]
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
SESSION = BASE / 'board_three_frame_session_20261102_r1'
OUT = REPO / 'evidence/C10_RC2_VIDEO_THREE_FRAME_20261102'


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def read(path):
    return json.loads(Path(path).read_text('utf-8-sig'))


def main():
    assert not (OUT / 'RESULT.json').exists(), 'Immutable final result exists'
    remote = read(SESSION / 'REMOTE_FILES.json')
    for item in remote:
        p = SESSION / item['path']
        assert p.stat().st_size == item['bytes'] and sha(p) == item['sha256'], str(p)
    m = read(SESSION / 'board_package/PACKAGE.json')
    assert sha(SESSION / 'board_package/PACKAGE.json') == \
        '510e4c99bae32553645baa76661ea46e28e850de56783005552ff59bce5083cb'
    r = read(SESSION / 'board_result/RESULT.json')
    assert r['status'] == 'PASS_THREE_GOOD_FRAMES_DDR_COMMIT_R0_NOT_SUSTAINED_VIDEO_OR_NPU'
    assert r['submitted_frames'] == 3 and r['done_bit_1'] and r['board_programmed']
    assert r['scanned_pango_devices'] == ['PG2L200H']
    assert r['shared_lock_acquired'] and r['shared_lock_released']
    assert not any(r[k] for k in ['automatic_retry', 'automatic_rollback', 'flash_written', 'sd_written'])
    records = v.decoder().parse((SESSION / 'board_result/combined.uart').read_text('ascii'))
    for phase, frame in enumerate(r['frames']):
        c, s = frame['chain'], frame['stable_r0']
        assert v.committed_frame(records[c['before']], records[c['after']], phase, phase, phase + 1) == c
        assert v.stable_display(records[s['before']], records[s['after']], phase + 1) == s
        assert r['ddr'][phase] == dict(bank=phase, phase=phase, matches=v.PIXELS,
                                      crc32=m['inputs'][phase]['expanded_crc32'])
    assert len(r['frames']) == len(r['ddr']) == 3
    archived = []

    def copy(p, relative):
        target = OUT / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        assert not target.exists(), str(target)
        shutil.copy2(p, target)
        assert sha(p) == sha(target)
        archived.append(dict(path=relative, bytes=target.stat().st_size, sha256=sha(target)))

    for p in sorted((SESSION / 'board_result').iterdir()):
        if p.is_file():
            copy(p, 'raw/board/' + p.name)
    for name in ['REMOTE_FILES.json', 'precheck.stdout', 'precheck.stderr', 'runner.stdout', 'runner.stderr']:
        copy(SESSION / name, 'raw/session/' + name)
    copy(SESSION / 'board_package/PACKAGE.json', 'raw/session/PACKAGE.json')
    for label, folder in [('stage', 'three_frame_stage_20261102_r1'),
                          ('execute', 'three_frame_board_20261102_r1'),
                          ('postcheck', 'three_frame_postcheck_20261102_r1')]:
        root = BASE / 'board_health_20261102' / folder
        t = read(root / 'TRANSPORT.json')
        assert t['exit_code'] == 0
        for name in ['stdout', 'stderr']:
            assert sha(root / name) == t[name + '_sha256']
        assert sha(t['source']) == t['source_sha256']
        for name in ['TRANSPORT.json', 'stdout', 'stderr']:
            copy(root / name, 'raw/transport/' + label + '/' + name)
    post = read(BASE / 'board_health_20261102/three_frame_postcheck_20261102_r1/stdout')
    assert post['lock'] == 'ACQUIRED_AND_RELEASED_FREE_NO_DEVICE_ACCESS'
    assert not post['config_service_active']
    result = dict(status=r['status'], recorded=datetime.now().astimezone().isoformat(),
        bitstream_sha256=v.BIT_SHA, firmware_bytes=3032, firmware_sha256=m['firmware_sha256'],
        adf_sha256=m['adf_sha256'], remote_all_files_verified=len(remote),
        frames=[dict(network_id=i, local_commit_sequence=i+1, bank=i,
                     packets=1317, pixels=v.PIXELS, blocks=1440, native_beats=115200,
                     aw=7200, b=7200, clean_commit=1, fault_deltas=0,
                     full_ddr_matches=v.PIXELS, crc32=r['ddr'][i]['crc32'],
                     stable_descriptor_r0_takes=f['stable_r0']['counter_delta']['c00.r0_take'])
                for i, f in enumerate(r['frames'])],
        safety=dict(true_byte_lock_released=True, uart_closed=True, config_service_active=False,
                    sram_retained=v.BIT_SHA, rollback_executed=False, flash_or_sd_write=False),
        old600=dict(status='FAIL_UNRESOLVED_PRESERVED',
                    same='Native sender binary and20us packet pacing; admission/WFIFO/RFIFO functional text unchanged',
                    different='Old physical bitstream/startup and600frame sustained load versus fresh39f00f93 and ACK-gated3frames',
                    inference='Sustained ingress/admission recovery or old physical RX margin remain hypotheses; no unique rootcause established'),
        limits=['ACK-gated good frames, not continuous10FPS or bank2to0 wrap qualification',
                'Zero packet/frame losses; no deliberate on-board packet-loss/abort injection',
                'R0 hardware takes verified; no new human per-pattern visual confirmation recorded',
                'No NPU/SD/face board inference qualification'], files=archived)
    (OUT / 'RESULT.json').write_text(json.dumps(result, indent=2) + '\n', 'utf-8')
    print(json.dumps(dict(status=result['status'], raw_files=len(archived),
                         remote_verified=len(remote)), indent=2))


if __name__ == '__main__':
    if sys.argv[1:] == ['verify-staged']:
        rows = read(OUT / 'RESULT.json')['files']
        for item in rows:
            path = (OUT / item['path']).relative_to(REPO).as_posix()
            blob = subprocess.check_output(['git', 'show', ':' + path], cwd=REPO)
            assert hashlib.sha256(blob).hexdigest() == item['sha256'], path
        print('PASS_STAGED_RAW_SHA', len(rows))
    else:
        main()
