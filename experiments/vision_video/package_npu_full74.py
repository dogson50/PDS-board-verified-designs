"""Freeze a file-checked one-shot Full74 board package; never program a device."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

HERE=Path(__file__).resolve().parent
BASE=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
OUT=BASE/'npu_full74_board_20261102_r3'
EVIDENCE=HERE.parents[1]/'evidence/C10_RC2_NPU_FULL74_BOARD_20261102/package_r1'


def read(path):
    return json.loads(Path(path).read_text('utf-8-sig'))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def main():
    package=OUT/'board_package'
    assert not package.exists() and not EVIDENCE.exists()
    prepared=read(OUT/'PREPARED.json')
    firmware=read(OUT/'firmware_r1/BUILT.json')
    graph=read(Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload/connected_graph.json'))['ops']
    manifest=read(BASE/'npu_prefix_board_20261102_r3/board_package/PACKAGE.json')
    package.mkdir()
    for name in ['npu_full74_board_run.py','npu_full74_protocol.py','npu_prefix_board_run.py',
                 'video_three_frame.py','video_diag_decode.py','video_diag_board_run.py']:
        shutil.copy2(HERE/name,package/name)
    for name in ['rc2_video_diag.sbit','rollback_prior_rc2.sbit']:
        shutil.copy2(BASE/'npu_prefix_board_20261102_r3/board_package'/name,package/name)
    for name in ['npu_full74.bin','npu_full74.c','full74_config.h','start.S','link.ld']:
        shutil.copy2(OUT/'firmware_r1'/name,package/name)
    shutil.copy2(OUT/'weights.bin',package/'weights.bin')
    for op in [58,61,64,67,70,73]:
        shutil.copy2(OUT/('op%d_act.bin'%op),package/('op%d_act.bin'%op))
    for key in ['real_weight_transport_bytes','weights_sha256','weight_spans','golden']:
        manifest[key]=prepared[key]
    for op,gold in zip(graph,manifest['golden']):
        gold['products']=op['h']*op['w']*op['cin']*op['cout']*op['k']**2 if op['kind']==1 else 0
    manifest.update(status='READY_FULL74_OFFLINE_NOT_BOARD',firmware_bytes=firmware['firmware_bytes'],
        firmware_sha256=firmware['firmware_sha256'],macs=firmware['macs'],
        post_reference=read(OUT/'POST_REFERENCE.json'),
        scope='Real CPU-streamed weight/bias,one real CAM0 frame,74 numeric CRCs,all6head tensors byte exact,real post reference. NotSD,face,continuous frames or ISR qualification.',
        initialization=firmware['initialization'],initialized_tail_bytes=firmware['initialized_tail_bytes'],
        board_gate='Requires NEW explicit one-shot authorization; same frozen39f00f93 SRAM,9280B firmware,one colorbar; no Flash/SD,stop first fault,no retry or automatic rollback')
    for key in ['real_weights_bytes','original_golden','segments','preprocess_crc32','steps','source_sha256']:
        manifest.pop(key,None)
    manifest['files']=[dict(path=p.name,bytes=p.stat().st_size,sha256=sha(p)) for p in sorted(package.iterdir()) if p.is_file()]
    (package/'PACKAGE.json').write_text(json.dumps(manifest,indent=2)+'\n','utf-8')
    checks=[]
    for label,command,expected in [
        ('directed_host',[sys.executable,'-B',str(HERE/'test_npu_full74_protocol.py')],0),
        ('precheck',[sys.executable,'-B',str(package/'npu_full74_board_run.py'),'precheck'],0),
        ('denied',[sys.executable,'-B',str(package/'npu_full74_board_run.py'),'run'],1)]:
        run=subprocess.run(command,capture_output=True,timeout=30)
        for suffix,content in [('stdout',run.stdout),('stderr',run.stderr)]:
            (OUT/(label+'.'+suffix)).write_bytes(content)
        assert run.returncode==expected,(label,run.stderr)
        checks.append(dict(name=label,exit_code=run.returncode))
    result=dict(status='PASS_OFFLINE_PACKAGE_NOT_CPU_SIM_OR_BOARD',
        package_manifest_sha256=sha(package/'PACKAGE.json'),
        firmware_bytes=firmware['firmware_bytes'],firmware_sha256=firmware['firmware_sha256'],
        weights_bytes=manifest['real_weight_transport_bytes'],macs=manifest['macs'],
        head_exact_bytes=sum(manifest['golden'][i]['bytes'] for i in [58,61,64,67,70,73]),
        checks=checks,board_actions=0,
        qualification='Original74 RAW/quant/ACT and post oracle crosschecks plus host fault gates/build; new firmware not run in CPU simulation or on board yet')
    (OUT/'PACKAGED.json').write_text(json.dumps(result,indent=2)+'\n','utf-8')
    EVIDENCE.mkdir(parents=True)
    for name in ['PACKAGED.json','POST_REFERENCE.json','directed_host.stdout','directed_host.stderr',
                 'precheck.stdout','precheck.stderr','denied.stdout','denied.stderr']:
        shutil.copy2(OUT/name,EVIDENCE/name)
    print(json.dumps(result,indent=2))


if __name__=='__main__':
    main()
