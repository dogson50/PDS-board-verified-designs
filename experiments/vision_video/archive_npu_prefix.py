"""Archive the terminated first board session without changing its raw result."""
from datetime import datetime
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

REPO = Path(__file__).resolve().parents[2]
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
SESSION = BASE / 'collected_npu_prefix_20261102_r1'
OUT = REPO / 'evidence/C10_RC2_NPU_PREFIX_BOARD_20261102/board_r1'


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def read(path):
    return json.loads(Path(path).read_text('utf-8-sig'))


def main():
    assert not OUT.exists(), 'Never overwrite a prior board archive'
    remote = read(SESSION/'REMOTE_FILES.json')
    for item in remote:
        p = SESSION/item['path']
        assert p.stat().st_size == item['bytes'] and sha(p) == item['sha256'], str(p)
    manifest = SESSION/'board_package/PACKAGE.json'
    assert sha(manifest) == '4857f1f39ed5cea459a883dc0e20fdca7bbf2281a15fcd0fecb2713193870eaf'
    r = read(SESSION/'board_result/RESULT.json')
    assert r['status'] == 'FAIL_STOP_NO_RETRY'
    assert r['done_bit_1'] and r['scanned_pango_devices'] == ['PG2L200H']
    assert r['submitted_frames'] == 0 and not r.get('npu_start_requested')
    assert r['golden_comparisons'] == []
    assert 'TimeoutExpired' in r['error'] and 'Get-NetIPAddress' in r['error']
    uart = (SESSION/'board_result/control.uart').read_bytes()
    assert b'NP0_WEIGHTS crc=782d630a\r\n' in uart
    assert uart.endswith(b'NP0_READY send_one_frame_then_g\r\n')
    assert not any(token in uart for token in [b'DIAG_FAIL', b'NP0_DONE', b'NP0_PASS'])
    archived = []

    def copy(source, relative):
        dest = OUT/relative
        dest.parent.mkdir(parents=True, exist_ok=True)
        assert not dest.exists(), str(dest)
        shutil.copy2(source, dest)
        assert sha(source) == sha(dest)
        archived.append(dict(path=relative, bytes=dest.stat().st_size, sha256=sha(dest)))

    for p in sorted((SESSION/'board_result').iterdir()):
        if p.is_file():
            copy(p, 'raw/board/'+p.name)
    for name in ['REMOTE_FILES.json', 'precheck.stdout', 'precheck.stderr', 'runner.stdout', 'runner.stderr']:
        copy(SESSION/name, 'raw/session/'+name)
    copy(manifest, 'raw/session/PACKAGE.json')
    for phase, label in [('stage','npu_prefix_stage_20261102_r1'),
                         ('precheck','npu_prefix_precheck_20261102_r1'),
                         ('execute','npu_prefix_board_20261102_r1'),
                         ('postcheck','npu_prefix_postcheck_20261102_r1')]:
        folder = BASE/'board_health_20261102'/label
        t = read(folder/'TRANSPORT.json')
        assert t['exit_code'] == (1 if phase == 'execute' else 0)
        for name in ['stdout', 'stderr']:
            assert sha(folder/name) == t[name+'_sha256']
        for name in ['TRANSPORT.json', 'stdout', 'stderr']:
            copy(folder/name, 'raw/transport/'+phase+'/'+name)
    post = read(BASE/'board_health_20261102/npu_prefix_postcheck_20261102_r1/stdout')
    assert post['lock'] == 'ACQUIRED_AND_RELEASED_FREE_NO_DEVICE_ACCESS'
    assert not post['config_service_active'] and not post['uart_opened']
    result = dict(status='NPU_NOT_STARTED_HOST_NIC_QUERY_TIMEOUT',
        recorded=datetime.now().astimezone().isoformat(),
        raw_status=r['status'], bitstream_sha256=r['bitstream_sha256'],
        firmware_sha256=r['firmware_sha256'], firmware_bytes=9808,
        configuration_done=True, real_weights_crc32='782d630a',
        submitted_frames=0, npu_start_requested=False, golden_compared_bytes=0,
        first_failure='Unchanged qualified host Get-NetIPAddress/Get-NetAdapter/Get-NetNeighbor query exceeded30s; no board input or NPU start',
        hardware_failure_proven=False, new_rtl_or_bitstream_required=False,
        safety=dict(lock_free=True, uart_closed=True, config_service_active=False,
                    automatic_retry=False, rollback_executed=False, flash_or_sd_written=False,
                    sram_retained=r['bitstream_sha256'], cpu_state='NP0_READY waiting s/g'),
        authorization='This one board session consumed; any new input/computation requires new authorization',
        remote_all_files_sha_verified=len(remote), files=archived)
    (OUT/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n','utf-8')
    print(json.dumps(dict(status=result['status'], remote_verified=len(remote), archived=len(archived))))


if __name__ == '__main__':
    if sys.argv[1:] == ['verify-staged']:
        rows = read(OUT/'RESULT.json')['files']
        for row in rows:
            path = (OUT/row['path']).relative_to(REPO).as_posix()
            assert hashlib.sha256(subprocess.check_output(['git','show',':'+path],cwd=REPO)).hexdigest() == row['sha256'], path
        print('PASS_STAGED_RAW_SHA',len(rows))
    else:
        main()
