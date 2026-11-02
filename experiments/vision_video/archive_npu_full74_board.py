"""Verify and retain the one-shot Full74 board evidence without device access."""
from datetime import datetime
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import zlib

import npu_full74_protocol as protocol
import video_three_frame as video

REPO = Path(__file__).resolve().parents[2]
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
SESSION = BASE / 'collected_npu_full74_20261102_r1'
OUT = REPO / 'evidence/C10_RC2_NPU_FULL74_BOARD_20261102/board_r1'
MANIFEST_SHA = 'cc22395ceb582558685bb239b53d7c9ebf062d9533dd72ace02f0afd00b972b2'
PASS = 'PASS_REAL_CPU_GRAPH74_CRC74_EXACT_HEADS_POST_COLORBAR_NOT_SD_FACE_OR_REARM'


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def read(path):
    return json.loads(Path(path).read_text('utf-8-sig'))


def main():
    assert not OUT.exists(), 'Never replace board evidence'
    remote = read(SESSION / 'REMOTE_FILES.json')
    for item in remote:
        p = SESSION / item['path']
        assert p.stat().st_size == item['bytes'] and sha(p) == item['sha256'], str(p)
    package, board = SESSION / 'board_package', SESSION / 'board_result'
    assert sha(package / 'PACKAGE.json') == MANIFEST_SHA
    m, r = read(package / 'PACKAGE.json'), read(board / 'RESULT.json')
    for item in m['files']:
        p = package / item['path']
        assert p.stat().st_size == item['bytes'] and sha(p) == item['sha256'], str(p)
    assert r['bitstream_sha256'] == video.BIT_SHA
    assert r['firmware_sha256'] == m['firmware_sha256']
    assert not any(r[k] for k in ['automatic_retry', 'automatic_rollback', 'flash_written', 'sd_written'])
    raw = (board / 'combined.uart').read_bytes()
    numeric, compute = [], None
    if r['status'] == PASS:
        assert r['scanned_pango_devices'] == ['PG2L200H'] and r['done_bit_1']
        assert r['shared_lock_acquired'] and r['shared_lock_released']
        assert r['submitted_frames'] == 1 and r['npu_start_requested']
        assert r['weight_transfer']['bytes'] == 3169088
        assert r['weight_transfer']['spans'] == 4367
        assert r['weight_transfer']['all_physical_readback_crc_match']
        stripped = raw
        for op in [58, 61, 64, 67, 70, 73]:
            gold = m['golden'][op]
            actual = (board / ('op%d_actual.bin' % op)).read_bytes()
            expected = (package / ('op%d_act.bin' % op)).read_bytes()
            independent = BASE / ('npu_full74_board_20261102_r3/op%d_act.bin' % op)
            assert actual == expected == independent.read_bytes()
            assert len(actual) == gold['bytes']
            assert hashlib.sha256(actual).hexdigest() == gold['sha256']
            assert '%08x' % zlib.crc32(actual) == gold['crc32']
            header = ('N74_BINARY_BEGIN op=%08x bytes=%08x\r\n' % (op, len(actual))).encode()
            assert stripped.count(header) == 1
            index = stripped.index(header) + len(header)
            assert stripped[index:index + len(actual)] == actual
            assert stripped[index + len(actual):].startswith(b'\r\nN74_BINARY_END\r\n')
            stripped = stripped[:index] + stripped[index + len(actual):]
            numeric.append(dict(op=op, bytes=len(actual), mismatches=0,
                                crc32=gold['crc32'], sha256=gold['sha256']))
        assert stripped == (board / 'control.uart').read_bytes()
        text = stripped.decode('ascii')
        assert text.endswith('N74_PASS ops=74 numeric_crc=74 post=1 sd=0 face=0\r\n')
        assert 'TRAP' not in text and 'DIAG_FAIL' not in text
        compute = protocol.check_compute(text, m)
        assert compute == r['compute']
        decoder = video.decoder()
        snapshots = decoder.parse(text)
        chain = r['input_chain']
        assert video.committed_frame(snapshots[chain['before']], snapshots[chain['after']], 0, 0, 1) == chain
        assert not decoder.compare(snapshots[chain['after']], snapshots[max(snapshots)])['fault_deltas']
    post = read(BASE / 'board_health_20261102/npu_full74_postcheck_20261102_r1/stdout')
    assert post['lock'] == 'ACQUIRED_AND_RELEASED_FREE_NO_DEVICE_ACCESS'
    assert not post['config_service_active'] and not post['uart_opened'] and not post['jtag_accessed']
    files = []

    def copy(source, relative):
        target = OUT / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        assert not target.exists()
        shutil.copy2(source, target)
        assert sha(source) == sha(target)
        files.append(dict(path=relative, bytes=target.stat().st_size, sha256=sha(target)))

    for p in sorted(board.iterdir()):
        if p.is_file():
            copy(p, 'raw/board/' + p.name)
    for name in ['REMOTE_FILES.json', 'precheck.stdout', 'precheck.stderr', 'runner.stdout', 'runner.stderr']:
        copy(SESSION / name, 'raw/session/' + name)
    copy(package / 'PACKAGE.json', 'raw/session/PACKAGE.json')
    for phase in ['execute', 'postcheck', 'progress']:
        label = 'npu_full74_%s_20261102_r1' % ('board' if phase == 'execute' else phase)
        folder = BASE / 'board_health_20261102' / label
        t = read(folder / 'TRANSPORT.json')
        assert sha(t['source']) == t['source_sha256']
        if phase != 'execute' or r['status'] == PASS:
            assert t['exit_code'] == 0
        for name in ['stdout', 'stderr']:
            assert sha(folder / name) == t[name + '_sha256']
        for name in ['TRANSPORT.json', 'stdout', 'stderr']:
            copy(folder / name, 'raw/transport/' + phase + '/' + name)
    result = dict(status=r['status'], recorded=datetime.now().astimezone().isoformat(),
        bitstream_sha256=video.BIT_SHA, package_manifest_sha256=MANIFEST_SHA,
        adf_sha256='a0c2cfa7d825923a2c41b961efec9cc688ce1797338ed704a4bcd2a27935eeba',
        firmware_bytes=m['firmware_bytes'], firmware_sha256=m['firmware_sha256'],
        cpu_hz=125000000, npu_hz=50000000,
        real_weight_bias_bytes=3169088, initialized_tail_bytes=2368, computed_output_preload_bytes=0,
        head_numeric=numeric, exact_compared_bytes=sum(g['bytes'] for g in numeric), compute=compute,
        remote_files_sha_verified=len(remote), safety=post,
        error=r.get('error'), raw_failure_codes=re.findall(rb'DIAG_FAIL code=([0-9a-f]{8})', raw),
        rollback='Not executed; retain same39f00f93 SRAM and terminal CPU state. No Flash/SD write.',
        limits=['Reference COCO80 colorbar; not final face or nonzero detection board qualification',
                'Not SD loading,continuous NPU rearm,ISR reentry or productionFPS',
                '74intermediate CRCs plus6complete byte-exact heads; no claim of all intermediate byte readback'],
        files=files)
    result['raw_failure_codes'] = [v.decode('ascii') for v in result['raw_failure_codes']]
    (OUT / 'RESULT.json').write_text(json.dumps(result, indent=2) + '\n', 'utf-8')
    print(json.dumps({k: v for k, v in result.items() if k not in ['files', 'safety']}, indent=2))


if __name__ == '__main__':
    if sys.argv[1:] == ['verify-staged']:
        for row in read(OUT / 'RESULT.json')['files']:
            path = (OUT / row['path']).relative_to(REPO).as_posix()
            assert hashlib.sha256(subprocess.check_output(['git', 'show', ':' + path], cwd=REPO)).hexdigest() == row['sha256'], path
        print('PASS_STAGED_RAW_SHA')
    else:
        main()
