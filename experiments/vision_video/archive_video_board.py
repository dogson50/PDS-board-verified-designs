"""Verify and archive the completed single-frame board session; no hardware access."""
from datetime import datetime
import hashlib
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import sys

REPO = Path(__file__).resolve().parents[2]
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
SESSION = BASE / 'board_diag_20261102_r1'
OUT = REPO / 'evidence/C10_RC2_VIDEO_BOARD_20261102'
TRANSPORT = BASE / 'board_health_20261102'


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def load(name):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    assert not (OUT / 'RESULT.json').exists(), 'Completed immutable evidence already exists'
    remote_files = read(SESSION / 'REMOTE_FILES.json')
    result = read(SESSION / 'board_result/RESULT.json')
    assert result['status'] == 'FAIL_VIDEO_CHAIN_CAPTURED_NO_RETRY'
    assert result['board_programmed'] and result['done_bit_1'] and result['submitted_frames'] == 1
    assert result['scanned_pango_devices'] == ['PG2L200H']
    assert result['shared_lock_acquired'] and result['shared_lock_released']
    OUT.mkdir(exist_ok=True)
    archived = []

    def copy(source, relative):
        target = OUT / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        if not target.exists():
            shutil.copy2(source, target)
        assert sha(source) == sha(target)
        archived.append(dict(path=relative, source=str(source), bytes=target.stat().st_size, sha256=sha(target)))

    remote = {Path(item['path']).as_posix(): item for item in remote_files}
    for source in sorted((SESSION / 'board_result').rglob('*')):
        if not source.is_file():
            continue
        relative = source.relative_to(SESSION / 'board_result').as_posix()
        item = remote['board_result/' + relative]
        assert source.stat().st_size == item['bytes'] and sha(source) == item['sha256']
        copy(source, 'raw/board/' + relative)
    copy(SESSION / 'REMOTE_FILES.json', 'raw/REMOTE_FILES.json')
    for name in ['preflight', 'prepare', 'execute', 'postcheck']:
        folder = TRANSPORT / ('video_diag_authorized_' + name + '_r1')
        row = read(folder / 'TRANSPORT.json')
        assert row['exit_code'] == (1 if name == 'execute' else 0)
        for file in ['stdout', 'stderr']:
            assert sha(folder / file) == row[file + '_sha256']
        assert sha(row['source']) == row['source_sha256']
        for file in ['TRANSPORT.json', 'stdout', 'stderr']:
            copy(folder / file, 'raw/transport/' + name + '/' + file)
        copy(row['source'], 'raw/control/' + Path(row['source']).name)

    post = read(TRANSPORT / 'video_diag_authorized_postcheck_r1/stdout')
    assert post['lock'] == 'ACQUIRED_AND_RELEASED_FREE_NO_DEVICE_ACCESS'
    assert post['config_service_active'] is False
    decoder, runner = load('video_diag_decode'), load('video_diag_board_run')
    records = decoder.parse((SESSION / 'board_result/combined.uart').read_text(encoding='ascii'))
    before, after = records[0], records[2]
    chain = decoder.compare(before, after)
    assert chain['complete_counter_chain'] and runner.geometry_ok(chain['counter_delta'], after, before)
    assert result['ddr_complete'] and result['selected_bank'] == 0
    assert result['ddr'][0]['matches'] == 921600 and result['ddr'][0]['crc'] == 0x1a0dabc3
    test = subprocess.run([sys.executable, '-B', '-X', 'utf8', str(Path(__file__).with_name('test_video_board_identity.py'))],
                          capture_output=True, cwd=REPO)
    (OUT / 'identity_regression.log').write_bytes(test.stdout + test.stderr)
    assert test.returncode == 0
    raw_source = BASE / 'rc2_video_diag_r1/source/RFIFO_VIDEO.v'
    manifest = read(BASE / 'rc2_video_diag_r1/timing_repair_r1/MANIFEST.json')
    entry = next(i for i in manifest['inputs'] if Path(i['path']).name == 'RFIFO_VIDEO.v')
    assert sha(raw_source) == entry['sha256']
    final = dict(
        status='PASS_SINGLE_FRAME_720P_DDR_COMMIT_R0_VISIBLE_USER_REPORTED',
        recorded_at=datetime.now().astimezone().isoformat(), source_commit='d0a36ff4dde068b14ed8160180f6f9278bba2839',
        bitstream_sha256=result['bitstream_sha256'], firmware_sha256=result['firmware_sha256'],
        adf_sha256='a0c2cfa7d825923a2c41b961efec9cc688ce1797338ed704a4bcd2a27935eeba',
        programmed_once=True, submitted_frames=1, done_bit_1=True, bank=0,
        chain=chain, complete_ddr_pixels=921600, crc32='1a0dabc3',
        identities=dict(cam0_wire_frame_id=after['words'][0xa4c], r0_local_commit_sequence=after['words'][0xc1c],
                        sequence_seen=bool(after['words'][0xc20] & 0x40),
                        source=str(raw_source), source_sha256=sha(raw_source),
                        rule='RFIFO_VIDEO.v:165 reset0;170 increments on I_R0_frame_done;124 queues into descriptor;142 exposes sequence. CAM0 frame ID is independent'),
        original_runner_status=result['status'],
        original_failure='Test oracle wrongly required local R0 commit sequence1 == CAM0 wireID0; raw FAIL/exit1 retained unchanged',
        correction='No RTL/bitstream/stimulus/Golden change; independent networkID0, cleancommit1 and descriptor1 checked with 7 offline tests and prior twoframe RTL IDs1/8 -> sequences1/2',
        visual=dict(source='User conversation', exact_feedback='现场反馈，屏幕出现彩色条纹',
                    observed='Color stripes visible', photo_sha256=None,
                    limit='Human confirms stripes, not automated per-HDMI-pixel colorimetry or multi-frame reliability'),
        prior_failure='Original fae3063e 600-frame run only5760pixel prefix remains FAIL; this single-frame diagnostic run does not prove its historical rootcause',
        first_proven_abnormality='HOST_TEST_ORACLE_IDENTITY_CONFLATION; no hardware fault counter observed in this run',
        safety=dict(shared_lock_released=True, config_service_active=False, uart_closed=True,
                    configuration_retained='39f00f93 diagnostic SRAM', rollback_not_executed=True,
                    flash_written=False, sd_written=False, board_writes_after_failure=0),
        limits=['Single controlled test; not sustained video or production ownership under NPU competition',
                'No NPU inference/SD/face board qualification; no new externalIO or independentDRC signoff'],
        files=archived)
    (OUT / 'RESULT.json').write_text(json.dumps(final, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(dict(status=final['status'], originals=len(archived), evidence=str(OUT)), ensure_ascii=False))


if __name__ == '__main__':
    main()
