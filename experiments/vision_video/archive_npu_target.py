"""Transfer only a fresh offline package or archive verified target evidence."""
import argparse
from datetime import datetime
import hashlib
import inspect
import json
import os
from pathlib import Path
import shutil
import subprocess

import prepare_npu_target as target

OUT=target.OUT
EVIDENCE=target.EVIDENCE
REPO=target.HERE.parents[1]
SHA='6e9c11ccbf14060ab8588cacd17ca57f6bc2fba60e94c6e9cc8f6930ba45fd9e'


def transfer():
    package=OUT/'board_package'
    assert target.sha(package/'PACKAGE.json')==SHA
    created=target.read(target.BASE/'board_health_20261102/target_osd_stage_create_20261102_r1/stdout')
    assert created['status']=='FRESH_TARGET_STAGE_CREATED' and created['board_actions']==0
    folder=OUT/'transfer'
    folder.mkdir()
    scp=shutil.which('scp') or str(Path(os.environ['SystemRoot'])/'Sysnative/OpenSSH/scp.exe')
    command=[scp,'-i',str(Path.home()/'.ssh/id_ed25519_a800'),'-o','IdentitiesOnly=yes',
        '-o','BatchMode=yes','-o','StrictHostKeyChecking=yes','-o','ConnectTimeout=8',
        '-r',str(package),'xj_desktop@xiaojun.tail1d9244.ts.net:C:/Users/xj_desktop/c10_npu_target_osd_20261102_r1/']
    run=subprocess.run(command,capture_output=True,timeout=90)
    (folder/'stdout').write_bytes(run.stdout)
    (folder/'stderr').write_bytes(run.stderr)
    target.write(folder/'TRANSFER.json',dict(command=command,exit_code=run.returncode,
        package_manifest_sha256=SHA,recorded=datetime.now().astimezone().isoformat(),board_actions=0))
    assert run.returncode==0,run.stderr
    print('PASS_FRESH_OFFLINE_PACKAGE_TRANSFER_NO_DEVICE_ACCESS')


def archive():
    result_path=EVIDENCE/'OFFLINE.json'
    assert not result_path.exists()
    assert target.sha(OUT/'board_package/PACKAGE.json')==SHA
    frozen=target.check_frozen()
    # Independently recheck all 49 collected remote baseline files and UART heads.
    session=target.BASE/'collected_npu_full74_20261102_r1'
    original=target.read(session/'REMOTE_FILES.json')
    for row in original:
        p=session/row['path']
        assert p.stat().st_size==row['bytes'] and target.sha(p)==row['sha256']
    import npu_full74_protocol as protocol
    board=target.read(session/'board_result/RESULT.json')
    assert protocol.check_compute((session/'board_result/control.uart').read_text(),frozen)==board['compute']
    prepared=target.read(OUT/'PREPARED.json')
    verified=target.read(OUT/'POST_VERIFIED.json')
    for p,digest in verified['source_sha256'].items():
        assert target.sha(p)==digest,'Changed verified source:'+p
    read_only=target.BASE/'board_health_20261102/target_osd_readonly_20261102_r1'
    remote=target.BASE/'board_health_20261102/target_osd_remote_precheck_20261102_r1'
    terminal=target.read(read_only/'stdout')
    checked=target.read(remote/'stdout')
    assert terminal['board_writes']==0 and not terminal['config_service_active']
    assert checked['exit_code']==0 and checked['package_manifest_sha256']==SHA and checked['board_actions']==0
    sources=EVIDENCE/'source'
    sources.mkdir()
    for name in ['prepare_npu_target.py','archive_npu_target.py','npu_target_remote_stage.py',
                 'npu_target_remote_execute.py','npu_target_preview.ps1','npu_target_osd.h',
                 'npu_target_osd_host.cpp','npu_target_post_host.cpp','tb_npu_target_osd.sv',
                 'test_npu_target_osd.py','npu_full74.c','npu_full74_protocol.py','npu_full74_reference.cpp','npu_full74_board_run.py']:
        shutil.copy2(target.HERE/name,sources/name)
    for name in ['target_input.png','expected_overlay.png']:
        shutil.copy2(OUT/name,EVIDENCE/name)
    for name in ['full74_config.h','start.S','link.ld','npu_target_osd.h','npu_full74.c','video_diag_snapshot.c']:
        shutil.copy2(OUT/'firmware'/name,sources/('firmware_'+name))
    for label,folder in [('readonly',read_only),('remote_precheck',remote),('transfer',OUT/'transfer')]:
        shutil.copytree(folder,EVIDENCE/label)
    for attempt in ['post_rtl','post_rtl_r2','post_rtl_r3']:
        folder=OUT/attempt
        dest=EVIDENCE/attempt
        dest.mkdir()
        for p in folder.iterdir():
            if p.is_file() and p.suffix in ['.sv','.h','.hex','.txt']:
                shutil.copy2(p,dest/p.name)
    # Preserve the unsupported-unroll compile and the newline-only checker failure.
    failures=dict(first='post_compile: Verilator default unroll insufficient for300 reset entries; fixed using existing project1024/100000 settings',
        second='post_r2: actual post RTL all fields PASS; raw text byte comparison rejected CRLF/LF; checker now parses hexadecimal records',
        final='post_r3: unchanged RTL arithmetic; aggregate and all24record fields exact,actual records through helper/OSD full720pPASS')
    files=[dict(path=p.relative_to(EVIDENCE).as_posix(),bytes=p.stat().st_size,sha256=target.sha(p))
        for p in sorted(EVIDENCE.rglob('*')) if p.is_file()]
    target.write(result_path,dict(status='PASS_OFFLINE_TARGET_READY_AWAIT_NEW_BOARD_AUTHORIZATION',
        recorded=datetime.now().astimezone().isoformat(),baseline_commit='bb6aecd87b2b11df34b1ff52b0c41eff823b1b2d',
        baseline_remote_files_rechecked=len(original),package_manifest_sha256=SHA,
        package=str(OUT/'board_package'),remote_package='C:/Users/xj_desktop/c10_npu_target_osd_20261102_r1/board_package',
        bitstream_sha256=frozen['bitstream_sha256'],cpu_hz=125000000,npu_hz=50000000,
        firmware=target.read(OUT/'BUILT.json'),input_contract=prepared['input_contract'],post=prepared['post_reference']['target'],
        current_source_sha256={str(p):target.sha(p) for p in sorted(sources.iterdir())},
        prepare_function_sha256=hashlib.sha256(inspect.getsource(target.prepare).encode()).hexdigest(),
        source_note='PREPARED records the script SHA at numerical generation; final source snapshot adds verification/packaging stages with the same prepare function.',
        directed_failures_preserved=failures,remote_check=checked,readonly_state=terminal,files=files,
        board_actions=0,board_status='NOT_RUN_PERMISSION_REQUIRED',
        limits='ReferenceCOCO80,notface/SD/rearm/continuousCamera or productionFPS. Host helper and post-onlyRTL replay are explicitly offline;newRV32firmware has BUILD qualification only.'))
    print('PASS_OFFLINE_ARCHIVE',len(files),'files;baseline49checked;board_actions0')


def collect_board():
    import npu_full74_protocol as protocol
    import video_three_frame as video
    folder=OUT/'board_collected'
    folder.mkdir()
    scp=shutil.which('scp') or str(Path(os.environ['SystemRoot'])/'Sysnative/OpenSSH/scp.exe')
    command=[scp,'-i',str(Path.home()/'.ssh/id_ed25519_a800'),'-o','IdentitiesOnly=yes',
        '-o','BatchMode=yes','-o','StrictHostKeyChecking=yes','-o','ConnectTimeout=8','-r',
        'xj_desktop@xiaojun.tail1d9244.ts.net:C:/Users/xj_desktop/c10_npu_target_osd_20261102_r1',str(folder)]
    run=subprocess.run(command,capture_output=True,timeout=90)
    (folder/'stdout').write_bytes(run.stdout);(folder/'stderr').write_bytes(run.stderr)
    assert run.returncode==0,run.stderr
    session=folder/'c10_npu_target_osd_20261102_r1'
    remote=target.read(session/'REMOTE_FILES.json')
    for row in remote:
        p=session/row['path']
        assert p.stat().st_size==row['bytes'] and target.sha(p)==row['sha256']
    package,board=session/'board_package',session/'board_result'
    assert target.sha(package/'PACKAGE.json')==SHA
    manifest=target.read(package/'PACKAGE.json')
    for row in manifest['files']:
        assert target.sha(package/row['path'])==row['sha256']
    result=target.read(board/'RESULT.json')
    stripped=(board/'combined.uart').read_bytes()
    if result['status'].startswith('PASS_REAL_CPU_GRAPH74_NONZERO'):
        assert result['submitted_frames']==1 and result['npu_start_requested']
        assert result['shared_lock_acquired'] and result['shared_lock_released']
        assert result['weight_transfer']['all_physical_readback_crc_match']
        assert result['weight_transfer']['bytes']==3169088 and result['weight_transfer']['spans']==4367
        assert not any(result[k] for k in ['automatic_retry','automatic_rollback','flash_written','sd_written'])
        assert result['scanned_pango_devices']==['PG2L200H'] and result['done_bit_1']
        for op in [58,61,64,67,70,73]:
            actual=(board/('op%d_actual.bin'%op)).read_bytes()
            assert actual==(package/('op%d_act.bin'%op)).read_bytes()==(OUT/('op%d_act.bin'%op)).read_bytes()
            marker=('N74_BINARY_BEGIN op=%08x bytes=%08x\r\n'%(op,len(actual))).encode()
            assert stripped.count(marker)==1
            index=stripped.index(marker)+len(marker)
            assert stripped[index:index+len(actual)]==actual
            assert stripped[index+len(actual):].startswith(b'\r\nN74_BINARY_END\r\n')
            stripped=stripped[:index]+stripped[index+len(actual):]
        assert stripped==(board/'control.uart').read_bytes()
        text=stripped.decode('ascii')
        assert text.endswith('N74_PASS ops=74 numeric_crc=74 post=1 sd=0 face=0\r\n')
        assert protocol.check_compute(text,manifest)==result['compute']
        decoder=video.decoder();snapshots=decoder.parse(text);chain=result['input_chain']
        assert video.committed_frame(snapshots[chain['before']],snapshots[chain['after']],0,0,1)==chain
        assert video.stable_display(snapshots[chain['after']],snapshots[max(snapshots)],1)==result['display_interval']
    dest=EVIDENCE/'board_r1'
    dest.mkdir()
    shutil.copytree(board,dest/'raw')
    for name in ['REMOTE_FILES.json','runner.stdout','runner.stderr','precheck.stdout','precheck.stderr']:
        shutil.copy2(session/name,dest/name)
    shutil.copy2(package/'PACKAGE.json',dest/'PACKAGE.json')
    target.write(dest/'RESULT.json',dict(status=result['status'],package_manifest_sha256=SHA,
        remote_files_sha_verified=len(remote),board=result,physical_hdmi_visual_confirmation='PENDING_USER',
        limits='COCO80 nonzero single-frame arithmetic/OSD ACK only; notface/SD/rearm/continuousCamera/productionFPS'))
    print('PASS_ARCHIVED_RAW_IDENTITY',result['status'],len(remote))


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',choices=['transfer','archive','collect-board'])
    globals()[parser.parse_args().action.replace('-','_')]()
