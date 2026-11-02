"""Recheck real CPU/NPU bytes, protocol snapshots and transport identities offline."""
from datetime import datetime
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import zlib

import video_three_frame as video

REPO=Path(__file__).resolve().parents[2]
BASE=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
SESSION=BASE/'collected_npu_prefix_20261102_r2'
OUT=REPO/'evidence/C10_RC2_NPU_PREFIX_BOARD_20261102/board_r2'


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def read(path):
    return json.loads(Path(path).read_text('utf-8-sig'))


def main():
    assert not OUT.exists(), 'Never replace a board result'
    remote=read(SESSION/'REMOTE_FILES.json')
    for item in remote:
        p=SESSION/item['path']
        assert p.stat().st_size==item['bytes'] and sha(p)==item['sha256'],str(p)
    package=SESSION/'board_package'
    assert sha(package/'PACKAGE.json')=='67704388c6154374961e902970c2551997aa4df5e5739cfbddc91c0772c9bd21'
    m=read(package/'PACKAGE.json')
    r=read(SESSION/'board_result/RESULT.json')
    assert r['status']=='PASS_REAL_CPU_NPU_PREFIX_OP0_OP1_EXACT_OUTPUT_NOT_FULL74_SD_OR_FACE'
    assert r['bitstream_sha256']==video.BIT_SHA and r['firmware_sha256']==m['firmware_sha256']
    assert r['scanned_pango_devices']==['PG2L200H'] and r['done_bit_1']
    assert r['shared_lock_acquired'] and r['shared_lock_released'] and r['submitted_frames']==1
    assert r['npu_start_requested'] and not any(r[k] for k in ['automatic_retry','automatic_rollback','flash_written','sd_written'])
    board=SESSION/'board_result'
    raw=(board/'combined.uart').read_bytes()
    stripped=raw
    comparisons=[]
    for gold in m['golden']:
        op=gold['op']
        actual=(board/('op%d_actual.bin'%op)).read_bytes()
        expected=(package/('op%d_act.bin'%op)).read_bytes()
        independent=BASE/('npu_prefix_board_20261102_r2/op%d_act.bin'%op)
        assert len(actual)==gold['bytes'] and actual==expected==independent.read_bytes()
        assert sha(board/('op%d_actual.bin'%op))==gold['sha256']
        assert '%08x'%zlib.crc32(actual)==gold['crc32']
        header=('NP0_BINARY_BEGIN op=%08x bytes=%08x\r\n'%(op,len(actual))).encode()
        assert stripped.count(header)==1
        index=stripped.index(header)+len(header)
        assert stripped[index:index+len(actual)]==actual
        assert stripped[index+len(actual):].startswith(b'\r\nNP0_BINARY_END\r\n')
        stripped=stripped[:index]+stripped[index+len(actual):]
        comparisons.append(dict(op=op,bytes=len(actual),mismatches=0,crc32=gold['crc32'],sha256=gold['sha256']))
    assert stripped==(board/'control.uart').read_bytes()
    text=stripped.decode('ascii')
    assert text.endswith('NP0_PASS ops=2 full74=0 sd=0 face=0\r\n')
    assert 'DIAG_FAIL' not in text and 'NP0_WEIGHTS crc=782d630a' in text
    crc=re.findall(r'NP0_CRC region=([0-9a-f]{8}) bytes=([0-9a-f]{8}) actual=([0-9a-f]{8}) expected=([0-9a-f]{8})',text)
    assert len(crc)==4
    expected_crc=[m['preprocess_crc32']['tile'],m['preprocess_crc32']['resize']]+[g['crc32'] for g in m['golden']]
    for i,(label,count,actual,expected) in enumerate(crc):
        assert int(label,16)==i and actual==expected==expected_crc[i]
        assert int(count,16)==[6553600,1228800,1638400,819200][i]
    done=re.findall(r'NP0_DONE cycles=([0-9a-f]{8}) cpu_cycles=([0-9a-f]{8}) p0=([0-9a-f]{8}) p1=([0-9a-f]{8}) peak=([0-9a-f]{8}) source_base=([0-9a-f]{8}) source_id=([0-9a-f]{8})',text)
    assert len(done)==1
    cycles,cpu,p0,p1,peak,bank,frame=[int(v,16) for v in done[0]]
    assert (p0,p1,peak,bank,frame)==(44236800,117964800,256,0,1)
    assert r['compute']['npu_cycles']==cycles and r['compute']['cpu_cycles']==cpu
    assert 'mode=poll_claim_no_mie' in text
    decoder=video.decoder()
    snapshots=decoder.parse(text)
    chain=r['input_chain']
    assert video.committed_frame(snapshots[chain['before']],snapshots[chain['after']],0,0,1)==chain
    assert not decoder.compare(snapshots[chain['after']],snapshots[max(snapshots)])['fault_deltas']
    post=read(BASE/'board_health_20261102/npu_prefix_host_fixed_postcheck_20261102_r1/stdout')
    assert post['lock']=='ACQUIRED_AND_RELEASED_FREE_NO_DEVICE_ACCESS'
    assert not post['config_service_active'] and not post['uart_opened'] and not post['jtag_accessed']
    files=[]

    def copy(source,relative):
        target=OUT/relative
        target.parent.mkdir(parents=True,exist_ok=True)
        assert not target.exists(),str(target)
        shutil.copy2(source,target)
        assert sha(source)==sha(target)
        files.append(dict(path=relative,bytes=target.stat().st_size,sha256=sha(target)))

    for p in sorted(board.iterdir()):
        if p.is_file():
            copy(p,'raw/board/'+p.name)
    for name in ['REMOTE_FILES.json','precheck.stdout','precheck.stderr','runner.stdout','runner.stderr']:
        copy(SESSION/name,'raw/session/'+name)
    copy(package/'PACKAGE.json','raw/session/PACKAGE.json')
    for phase,label in [('stage','npu_prefix_host_fixed_stage_20261102_r1'),
                        ('precheck','npu_prefix_host_fixed_precheck_20261102_r1'),
                        ('execute','npu_prefix_host_fixed_board_20261102_r1'),
                        ('postcheck','npu_prefix_host_fixed_postcheck_20261102_r1'),
                        ('link','npu_prefix_link_readonly_20261102_r1')]:
        folder=BASE/'board_health_20261102'/label
        t=read(folder/'TRANSPORT.json')
        assert t['exit_code']==0
        for name in ['stdout','stderr']:
            assert sha(folder/name)==t[name+'_sha256']
        assert sha(t['source'])==t['source_sha256']
        for name in ['TRANSPORT.json','stdout','stderr']:
            copy(folder/name,'raw/transport/'+phase+'/'+name)
    result=dict(status=r['status'],recorded=datetime.now().astimezone().isoformat(),
        bitstream_sha256=video.BIT_SHA,adf_sha256='a0c2cfa7d825923a2c41b961efec9cc688ce1797338ed704a4bcd2a27935eeba',
        package_manifest_sha256=sha(package/'PACKAGE.json'),firmware_sha256=m['firmware_sha256'],firmware_bytes=m['firmware_bytes'],
        cpu_hz=125000000,npu_hz=50000000,clocks='Frozen PLL/STA nominal frequencies; no new absolute frequency metrology',
        real_weight_bias_bytes=5232,real_weight_crc32='782d630a',
        numeric=comparisons,exact_compared_bytes=sum(g['bytes'] for g in comparisons),
        npu_cycles=cycles,cpu_cycles=cpu,macs=p0+p1,peak_macs_per_cycle=peak,
        preprocess_plus_two_ops_ms=cycles/50000,
        useful_macs_per_counted_cycle=(p0+p1)/cycles,
        whole_counted_window_peak_mac_utilization=(p0+p1)/(cycles*peak),
        source_bank=0,source_network_frame_id=0,source_local_commit_id=1,
        irq='Endpoint IRQ and SoC pending bit1 observed; source ACK then CLEAR/EOI; MIE disabled,polling,not ISR reentry qualification',
        protocol='One clean real CAM0 input commit; preprocessing CRCs and all video/AXI diagnostic fault deltas0 during computation',
        remote_files_sha_verified=len(remote),safety=post,
        rollback='Not executed; same39f00f93 SRAM retained,CPU stopped after NP0_PASS. No Flash/SD writes.',
        limits=['Not Graph74,SD model loading,final face model or NPU multi-frame rearm',
                'Peak utilization includes preprocessing and control; not isolated MAC kernel utilization',
                'First host-timeout FAIL preserved separately in ../board_r1'],files=files)
    (OUT/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n','utf-8')
    print(json.dumps({k:v for k,v in result.items() if k not in ['files','safety']},indent=2))


if __name__=='__main__':
    if sys.argv[1:]==['verify-staged']:
        rows=read(OUT/'RESULT.json')['files']
        for row in rows:
            path=(OUT/row['path']).relative_to(REPO).as_posix()
            assert hashlib.sha256(subprocess.check_output(['git','show',':'+path],cwd=REPO)).hexdigest()==row['sha256'],path
        print('PASS_STAGED_RAW_SHA',len(rows))
    else:
        main()
