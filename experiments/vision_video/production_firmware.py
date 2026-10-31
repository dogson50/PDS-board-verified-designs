"""Isolated continuous-video firmware, preserving the routed RC2 input snapshot."""
import argparse
import difflib
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'vision_closure'))
import run as c
import cpu
import release_candidate as rc

BASE = c.OUT.parent / 'vision_video_r1'
OUT = BASE / 'continuous_firmware_r1'
EVIDENCE = c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CONTINUOUS_FIRMWARE.json'


def prepare():
    rc.check_locked()
    locked = c.read(BASE / 'rc2/MANIFEST.json')
    origin = BASE / 'rc2/firmware/npu_service.c'
    builder = origin.with_name('build.sh')
    for path in [origin, builder]:
        row = next(v for v in locked['firmware'] if Path(v['path']) == path)
        if c.sha(path) != row['sha256']:
            raise RuntimeError('routed RC2 firmware snapshot changed')
    OUT.mkdir(exist_ok=False)
    text = original = origin.read_text()
    text = cpu.replace(text,
        '        if (!error)\n            error = c10_payload_load_model_part("C10/MODEL.SEG", C10_PAYLOAD_CAMERA);\n',
        '        /* VIDEO_INPUT=1 owns Camera pixels through W0/lease/native DDR.\n'
        '         * Only static weights and initial scratch are loaded from SD. */\n')
    text = cpu.replace(text, '    for(unsigned frame=0;frame<3u;++frame) {\n'
        '        if(soc_npu_execute(frame ? INFERENCE_RUN : GOLDEN_TEST,&soc_npu_result)!=0) break;',
        '    for(uint32_t frame=0;;++frame) {\n'
        '        if(soc_npu_execute(INFERENCE_RUN,&soc_npu_result)!=0) break;')
    text = cpu.replace(text, 'if(submit_osd()!=0) {npu_write(0x0f0,UINT32_C(0xbad09001));break;}',
        'if(submit_osd()!=0) {soc_npu_fault=UINT32_C(0x9001);npu_write(0x0f0,UINT32_C(0xbad09001));break;}')
    text = cpu.replace(text, '        if(frame<2u && native_rearm()!=0) {',
                            '        if(native_rearm()!=0) {')
    text = cpu.replace(text, '        }\n    }\n    vTaskDelete(NULL);',
        '        }\n        vTaskDelay(pdMS_TO_TICKS(1u));\n    }\n    vTaskDelete(NULL);')
    text = cpu.replace(text, 'Static weights stay resident. Frame preparation owns Camera and',
                            'Static weights stay resident. Video ingress owns Camera; preparation owns')
    source = OUT / 'npu_service.c'
    source.write_text(text)
    (OUT / 'service.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True), text.splitlines(True),
                                        fromfile='rc2/qualified_diagnostic.c', tofile='continuous_video/npu_service.c')))
    build = cpu.replace(builder.read_text(), cpu.wsl(origin), cpu.wsl(source))
    (OUT / 'build.sh').write_bytes(build.replace('\r\n', '\n').encode())
    row = {'status': 'PREPARED_NOT_EXECUTED', 'source_sha256': {str(p): c.sha(p) for p in [source, OUT / 'build.sh', OUT / 'service.patch']},
           'origin_sha256': {str(p): c.sha(p) for p in [origin, builder]},
           'changes': ['INFERENCE_RUN on every frame; no reference-image requirement',
                       'weights loaded once plus all initial scratch ZERO/CRC; skip obsolete packed Camera SD part only for VIDEO_INPUT=1',
                       'actual CPU detection-to-OSD submission then real rearm on every frame, including empty detections',
                       'yield1ms between frames; fail closed on NPU/OSD/rearm error; no unsafe automatic reset'],
           'limits': 'Separate app firmware for RC2 ABI50313704/VIDEO_INPUT1. No replacement of routed RC2 files, Boot image, constraints or physical qualification. SD build and SIM_ONLY build have distinct hashes and qualifications.'}
    c.write(OUT / 'PREPARED.json', row)
    c.write(EVIDENCE, row)
    print('CONTINUOUS_CAMERA_PROFILE_PREPARED_NO_FORMAL_FILES_CHANGED')


def build():
    rc.check_locked()
    m = c.read(OUT / 'PREPARED.json')
    for path, digest in m['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('prepared profile changed')
    results = {}
    for profile, preload in [('sd_required', '0'), ('sim_only_weights', '1')]:
        folder = OUT / profile
        folder.mkdir(exist_ok=False)
        output = folder / 'image'
        command = ['wsl', '-d', 'Ubuntu-A', '--', 'env',
                   'C10_FIRMWARE_OUT=' + cpu.wsl(output), 'C10_RUN_MODE=INFERENCE_RUN',
                   'C10_SIM_ONLY_PRELOADED=' + preload, 'bash', cpu.wsl(OUT / 'build.sh')]
        step = c.step(folder, 'build', command, 180)
        if step['exit_code']:
            c.write(EVIDENCE, dict(m, status='FAIL_BUILD', first_failure=step))
            raise RuntimeError('preserve first build failure')
        result = c.read(output / 'C10_FIRMWARE_BUILD_RESULT.json')
        if result['run_mode'] != 'INFERENCE_RUN' or result['sim_only_preloaded'] != (preload == '1'):
            raise RuntimeError('profile flags differ')
        inputs = result['input_sha256']
        # The inherited builder lists the formal service as provenance. The
        # compiled service for this profile is the separately locked input.
        for name in list(inputs):
            if Path(name).name == 'npu_service.c':
                inputs.pop(name)
        inputs[str(OUT / 'npu_service.c')] = c.sha(OUT / 'npu_service.c')
        results[profile] = {'status': 'BUILD_ONLY_NOT_EXECUTED', 'step': step,
                            'elf': result['elf'], 'app_bin': result['app_bin'], 'bundle': result['bundle'],
                            'toolchain': result['toolchain'], 'input_sha256': inputs,
                            'actual_service_source_sha256': m['source_sha256'],
                            'input_manifest_note': 'Actual compiled profile source and builder are locked separately; inherited builder provenance is not a runtime qualification.',
                            'scope': 'Real SD load required; not yet CPU/SD execution' if preload == '0' else
                                     'SIM_ONLY static model preloaded; no SD qualification'}
    row = dict(m, status='BUILD_PASS_CONTINUOUS_INFERENCE_SD_AND_SIM_PROFILES', profiles=results,
               reproduction='py -3 experiments/vision_video/production_firmware.py prepare; then build',
               joint_execution='NOT_EXECUTED_FOR_THESE_BINARIES')
    c.write(EVIDENCE, row)
    rc.check_locked()
    print(row['status'], {k: v['app_bin']['bytes'] for k, v in results.items()})


def prepare_sim():
    sys.path.insert(0, str(HERE))
    import cpu_scanout as joint
    m = c.read(EVIDENCE)
    previous = c.read(c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_HDMI_JOINT_r2.json')
    if previous['status'] != 'PASS_REAL_CPU_VIDEO_GRAPH74_ACTUAL_HDMI_R0_OSD':
        raise RuntimeError('finish current qualified joint test first')
    firmware = OUT / 'sim_only_weights/image/freertos_demo.app.bin'
    if cpu.wsl(firmware) != m['profiles']['sim_only_weights']['app_bin']['path']:
        raise RuntimeError('builder application location differs from its isolated profile')
    if c.sha(firmware) != m['profiles']['sim_only_weights']['app_bin']['sha256']:
        raise RuntimeError('built continuous simulation application changed')
    joint.ATTEMPT = 2
    joint.OUT = BASE / 'cpu_hdmi_continuous_r1'
    joint.OBJ = '/tmp/c10-video-cpu-hdmi-continuous-r1-obj'
    joint.prepare()
    source = joint.OUT / 'source/cpu_compare.cpp'
    text = original = source.read_text()
    text = cpu.replace(text, 'unsigned reset_drains=0,reset_acks=0;',
                        'unsigned production_starts=0;unsigned reset_drains=0,reset_acks=0;')
    text = cpu.replace(text, '   ++mmio_w;', '   ++mmio_w;if(d.wr_addr_i==8&&d.wr_data_i==1)++production_starts;')
    text = cpu.replace(text, '(frames==0&&v==0x600dcafe)||(frames>0&&v==0x600d1fce)',
                            'v==0x600d1fce')
    text = cpu.replace(text, 'frames<3&&frames==rearm_markers+1', 'frames<=3&&frames==rearm_markers+1')
    text = cpu.replace(text, 'prepare_capture(frames);', 'if(frames<3)prepare_capture(frames);')
    text = cpu.replace(text, 'rearm_markers==2&&irq_acks>=222',
                            'rearm_markers==3&&production_starts==4&&reset_drains==3&&reset_acks==3&&irq_acks>=222')
    text = cpu.replace(text, '"VIDEO_CPU_HDMI_NPU_PASS frames=3 ops=222 conv=189 ',
                            '"VIDEO_CPU_HDMI_NPU_PASS continuous=1 starts=4 rearms=3 frames=3 ops=222 conv=189 ')
    text = cpu.replace(text, '    done=true;',
        '    check(!d.video_frame_valid_o&&d.npu_generation_o==3,"fourth start reused stale camera lease");\n    done=true;')
    source.write_text(text)
    patch = joint.OUT / 'source/continuous_control.patch'
    patch.write_text(''.join(difflib.unified_diff(original.splitlines(True), text.splitlines(True),
                                                fromfile='diagnostic_joint.cpp', tofile='continuous_joint.cpp')))
    prep = c.read(joint.OUT / 'PREPARED.json')
    prep['source_sha256'][str(source)] = c.sha(source)
    prep['source_sha256'][str(patch)] = c.sha(patch)
    prep.update(firmware=str(firmware), firmware_sha256=c.sha(firmware),
                preparation_path_recovery='Windows wrapper resolves the built /mnt/a application through its known profile directory; first path-only exception occurred before bench creation/build. ELF/app bytes unchanged.',
                firmware_scope='Continuous production-control source with explicit SIM_ONLY static weights build; SD-required binary remains unexecuted.',
                control_contract='INFERENCE_RUN every frame,3 Graph74 calculations and rearms; fourth start must wait for a new video lease, no old-frame restart; same actual R0 HDMI scoreboard and first-frame full numeric oracle retained.')
    c.write(joint.OUT / 'PREPARED.json', prep)
    print('CONTINUOUS_CPU_HDMI_TEST_PREPARED_NOT_PASS')


def simulate(stage):
    sys.path.insert(0, str(HERE))
    import cpu_scanout as joint
    joint.ATTEMPT = 2
    joint.OUT = BASE / 'cpu_hdmi_continuous_r1'
    joint.OBJ = '/tmp/c10-video-cpu-hdmi-continuous-r1-obj'
    joint.EVIDENCE = c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_HDMI_CONTINUOUS.json'
    if stage == 'collect':
        joint.collect()
        row = c.read(joint.EVIDENCE)
        if any(row['counters'].get(k) != v for k, v in {'continuous': 1, 'starts': 4, 'rearms': 3}.items()):
            raise RuntimeError('continuous control census missing')
        row['continuous_control'] = 'Three actual frames calculated and rearmed; fourth real CPU start waits for a new W0 lease without rereading the old source.'
        c.write(joint.EVIDENCE, row)
        manifest = c.read(EVIDENCE)
        manifest['profiles']['sim_only_weights']['status'] = 'PASS_REAL_CPU_THREE_FRAMES_AND_FOURTH_START_WAIT_NEW_VIDEO'
        manifest.update(joint_execution={'path': str(joint.EVIDENCE), 'sha256': c.sha(joint.EVIDENCE)},
                        sd_required_binary='BUILD_ONLY_NOT_EXECUTED; SIM_ONLY control qualification cannot prove SD loading')
        c.write(EVIDENCE, manifest)
    else:
        joint.run(stage)


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage', choices=['prepare', 'build', 'prepare_sim', 'sim_build', 'sim_execute', 'collect'])
    a = p.parse_args()
    if a.stage.startswith('sim_'):
        simulate(a.stage[4:])
    elif a.stage == 'collect':
        simulate('collect')
    else:
        globals()[a.stage]()
