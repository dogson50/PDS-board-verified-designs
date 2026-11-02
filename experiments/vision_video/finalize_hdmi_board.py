"""Archive the completed boundary probe, verify identities and summarize facts.

Only read-only SCP is used. This entry never scans JTAG, opens UART or sends
video. The original 46-file archive and remote results remain immutable.
"""
import ast
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

REPO = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
OUT = REPO / 'evidence/C10_RC2_HDMI_BOARD_20261102'


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def main():
    assert not (OUT / 'RESULT.json').exists(), 'Preserve completed summary'
    original = read(OUT / 'RAW_INDEX.json')
    for item in original['files']:
        assert sha(OUT / item['file']) == item['sha256'], item['file']
    staging = BASE / 'hdmi_board_archive_20261102/boundary'
    staging.mkdir(exist_ok=False)
    scp = shutil.which('scp') or str(Path(os.environ['SystemRoot']) / 'Sysnative/OpenSSH/scp.exe')
    command = [scp, '-i', str(Path.home() / '.ssh/id_ed25519_a800'), '-o', 'IdentitiesOnly=yes',
               '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=yes', '-o', 'ConnectTimeout=8', '-r',
               'xj_desktop@xiaojun.tail1d9244.ts.net:C:/Users/xj_desktop/rc2_video_boundary_20261102_r1', str(staging)]
    run = subprocess.run(command, capture_output=True, timeout=40)
    assert run.returncode == 0, run.stderr.decode('utf-8', errors='replace')
    remote = staging / 'rc2_video_boundary_20261102_r1'
    boundary = read(remote / 'RESULT.json')
    assert boundary['status'] == 'COMPLETED_READ_ONLY_BOUNDARY_NOT_VIDEO_PASS'
    for item in boundary['files']:
        assert sha(remote / item['path']) == item['sha256']
    index = []

    def copy(path, relative):
        target = OUT / relative
        assert not target.exists(), target
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, target)
        assert sha(path) == sha(target)
        index.append(dict(file=relative, source=str(path), bytes=target.stat().st_size, sha256=sha(target)))

    for path in remote.iterdir():
        assert path.is_file()
        copy(path, 'raw/video_boundary/' + path.name)
    transport = BASE / 'board_health_20261102/hdmi_video_boundary_r1'
    record = read(transport / 'TRANSPORT.json')
    assert record['exit_code'] == 0 and record['status'] == 'FINISHED'
    assert sha(record['source']) == record['source_sha256']
    for name in ['stdout', 'stderr']:
        assert sha(transport / name) == record[name + '_sha256']
    for name in ['TRANSPORT.json', 'stdout', 'stderr']:
        copy(transport / name, 'raw/transport/hdmi_video_boundary_r1/' + name)
    copy(record['source'], 'raw/control/hdmi_video_boundary_r1.py')
    build = BASE / 'hdmi_video_boundary_r1'
    for name in ['BUILD.json', 'build0.log', 'build1.log', 'start.S', 'link.ld', 'hdmi_video_boundary.c', 'hdmi_osd_diagnostic.c', 'probe.bin']:
        copy(build / name, 'raw/offline/hdmi_video_boundary_r1/' + name)
    (OUT / 'BOUNDARY_INDEX.json').write_text(json.dumps(dict(files=index), indent=2) + '\n', encoding='utf-8')

    bitgen = read(REPO / 'evidence/C10_RC2_OFFLINE_DELIVERY_20261102/BITSTREAM.json')
    identity = read(REPO / 'evidence/C10_RC2_OFFLINE_DELIVERY_20261102/IDENTITY.json')
    for item in [bitgen['input_adf'], *bitgen['bitstreams'], identity['optimized_adf'], identity['manifest']]:
        assert sha(item['path']) == item['sha256'], item['path']
    manifest = read(identity['manifest']['path'])
    for item in manifest['inputs']:
        assert sha(item['path']) == item['sha256'], item['path']
    for path, digest in manifest['protected'].items():
        assert sha(path) == digest, path
    scripts = [HERE / name for name in ['collect_hdmi_board.py', 'hdmi_colorbar_preflight.py', 'hdmi_colorbar_run.py',
               'hdmi_osd_board.py', 'hdmi_osd_diagnostic.py', 'hdmi_video_probe.py', 'hdmi_video_probe_remote.py',
               'hdmi_video_boundary.py', 'finalize_hdmi_board.py']]
    for path in scripts:
        ast.parse(path.read_text(encoding='utf-8'), filename=str(path))
    bank_rows = re.findall(r'BANK=([0-9a-f]{8}) MATCHES=([0-9a-f]{8}) FIRST_BAD=([0-9a-f]{8}) ACTUAL=([0-9a-f]{8}) EXPECTED=([0-9a-f]{8}) LAST_MATCH=([0-9a-f]{8}) HIGH_BYTE_NONZERO=([0-9a-f]{8}) COMPLETE_ROWS=([0-9a-f]{8})', boundary['uart'])
    assert len(bank_rows) == 3
    keys = ['bank', 'matches', 'first_bad_pixel', 'actual', 'expected', 'last_match', 'nonzero_high_byte', 'complete_rows']
    banks = [dict(zip(keys, [int(v, 16) for v in row])) for row in bank_rows]
    assert banks[0]['first_bad_pixel'] == 5760 and banks[0]['complete_rows'] == 4
    source_names = ['colorbar2hdmi_ddr_test_125.sv', 'ethernet_video_link.sv', 'pc_video_udp_rx.v',
                    'pc_w0_admission.sv', 'WFIFO_VIDEO.v', 'DMA4DDR_ctrl_v1.v', 'RFIFO_VIDEO.v',
                    'hdmi_readout.sv', 'vision_soc_endpoint.sv', 'vision_detection_osd.sv', 'ms7210_ctl.v']
    source_refs = [item for item in manifest['inputs'] if Path(item['path']).name in source_names]
    assert len(source_refs) == len(source_names)
    row = dict(
        status='HDMI_OSD_VISIBLE_PASS_FULL_VIDEO_FAIL_FIRST_BOUNDARY_PARTIAL_W0_TO_COMPLETE_FRAME',
        at=datetime.now().astimezone().isoformat(), source_commit=subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO).decode().strip(),
        bitstream_sha256=bitgen['bitstreams'][0]['sha256'], adf_sha256=identity['optimized_adf']['sha256'],
        physical_observations=original['physical_observations'],
        colorbar=dict(host_submission='COMPLETED_600_FRAMES_790200_DATAGRAMS_EXIT0_NO_NEW_NIC_ERRORS', physical_display='FAIL_USER_BLACK_SCREEN', evidence='raw/colorbar/RESULT.json'),
        osd=dict(result='PASS_REAL_CPU_MMIO_PIXEL_COMMIT_AND_VISIBLE_GREEN_RECTANGLE_ON_SAME_RC2', frame_id='48444d31', generation=1,
                 firmware_bytes=1194, firmware_sha256='3c78818fe7c115e947222bca34036b7d09b1035832c977009d06af12942b7f1f',
                 evidence='raw/osd/diagnostic.uart', limits='Fixed diagnostic boxes, not NPU detections or video DDR scanout; no full RGB or long-duration stability claim'),
        simulation=dict(result='PASS_921600_ACTIVE_PIXELS_52736_GREEN_44_CDC_WRITES', evidence='raw/offline/hdmi_osd_diagnostic_r1/RESULT.json',
                        scope='Real frozen CDC/readout/OSD; register BFM, no CPU/DDR/PHY/physical HDMI qualification'),
        video_snapshot=dict(evidence='raw/video_snapshot/snapshot.uart', matches=8, samples=72,
                            interpretation='Exact eight color centers in bank0 row0 prove some ingress/W0 DDR writes, not complete RX/W0/R0 qualification'),
        video_boundary=dict(evidence='raw/video_boundary/snapshot.uart', firmware_sha256=boundary['firmware_sha256'], sampled_pixels=2764800,
                            banks=banks, prefix_bytes=23040, first_bad_row=4, first_bad_column=640,
                            fdma_block_equivalents=9, alignment_is_not_measured_descriptor_count=True,
                            cache_contract=read(build / 'BUILD.json')['cache_contract']),
        diagnosis=dict(
            proven=['839B firmware provides no video source and no NPU start; R0 requests automatically and requires successful W0 whole-frame commit',
                    'Same RC2 physical output displays a CPU-configured green rectangle; complete HDMI output failure is excluded for this observation',
                    'Some expected video pixels reached DDR, but retained buffers are not correct complete frames'],
            first_failed_boundary='Accepted partial W0 pixels -> valid complete video buffer / R0 scanout; exact first retained mismatch bank0 pixel5760,byte23040',
            not_yet_distinguished=['RGMII/FCS/packet losses', 'packet slot/admission abort or recovery', 'W0 FIFO overflow, FDMA stall or BRESP error', 'R0 state after a potential prior commit'],
            telemetry_gap='No CPU MMIO exposes raw/post-slot FCS, packet/filter/admission counters, W0 state/abort/commit/BRESP or R0 take. Do not infer live values from RTL names or an ambiguous LED photo.',
            next='One isolated read-only diagnostic snapshot interface for ingress/FCS/admission/W0/BRESP/R0, with CDC-safe capture and directed drop/overflow/abort/BRESP tests. No new synthesis/place/route/programming in this task.'),
        verification=dict(original_raw_files=len(original['files']), boundary_raw_files=len(index), original_raw_sha_unchanged=True,
                          candidate_inputs_sha_verified=len(manifest['inputs']), protected_files_sha_verified=len(manifest['protected']),
                          python_ast_checked=len(scripts), source_references=[dict(path=x['path'], sha256=x['sha256']) for x in source_refs]),
        terminal_state='Original RC2 SRAM bitstream retained; CPU runs completed read-only2156B probe, OSD green rectangle retained. COM7 closed and real byte lock released.',
        rollback='Not performed; FPGA configuration unchanged. Frozen V1 rollback package retained, no unrequested programming.',
        actions=dict(fpga_configuration=0, fpga_reset=0, new_synthesis_place_route=0, flash_sd_writes=0, cache_deletions=0),
        active_run=None)
    (OUT / 'RESULT.json').write_text(json.dumps(row, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(dict(status=row['status'], original_files=len(original['files']), boundary_files=len(index),
                         candidate_inputs_verified=len(manifest['inputs']), protected_verified=len(manifest['protected'])), indent=2))


if __name__ == '__main__':
    main()
