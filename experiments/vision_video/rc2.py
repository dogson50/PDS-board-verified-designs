"""One isolated video-enabled RC2 implementation; reuse the locked RC flow."""
import argparse
import copy
from pathlib import Path
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'vision_closure'))
import run as c
import release_candidate as rc
from implementation import no_other_heavy

RC1 = rc.OUT
OUT = c.OUT.parent / 'vision_video_r1/rc2'
EVIDENCE = c.REPO / 'evidence/C10_VIDEO_RC2_20261031'
BASE_BOUNDARIES = list(rc.BOUNDARIES)


def configure():
    rc.OUT = OUT
    rc.EVIDENCE = EVIDENCE
    rc.PROJECT = OUT / 'capacity_soc.pds'
    rc.BOUNDARIES = BASE_BOUNDARIES + ['video_boundary.fdc']


def prepare():
    original = rc.check_locked()
    joint = c.read(c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_JOINT.json')
    if joint['status'] != 'PASS_REAL_CPU_VIDEO_GRAPH74_OSD':
        raise RuntimeError('real CPU/video/Graph74/actual post-to-OSD gate not passed')
    # PDS must not inherit a component-only or old RC functional claim.
    component = {}
    for name in ['PIPELINE_MODELSIM', 'PIPELINE_VERILATOR', 'LEASE_MODELSIM', 'LEASE_VERILATOR',
                 'OSD_MODELSIM', 'OSD_VERILATOR', 'W0_MODELSIM', 'W0_VERILATOR',
                 'READOUT_MODELSIM', 'READOUT_VERILATOR']:
        p = c.REPO / 'evidence/C10_VIDEO_DDR_20261031' / (name + '.json')
        if not c.read(p)['status'].startswith('PASS'):
            raise RuntimeError('component qualification missing: ' + name)
        component[name] = {'path': str(p), 'sha256': c.sha(p)}
    if (OUT / 'MANIFEST.json').exists():
        raise RuntimeError('do not replace RC2 snapshot')
    deltas = c.read(OUT / 'source/MANIFEST.json')
    for p, digest in deltas['inputs'].items():
        if c.sha(p) != digest:
            raise RuntimeError('integrated source delta changed')
    for p, digest in joint['source_sha256'].items():
        if c.sha(p) != digest:
            raise RuntimeError('joint test source changed')
    script = (RC1 / 'synth.tcl').read_text()
    script = script.replace(RC1.as_posix(), OUT.as_posix())
    manifest = copy.deepcopy(original)
    records = []
    for group in ['inputs', 'rom_inputs', 'headers']:
        for row in manifest[group]:
            old = Path(row['path'])
            target = OUT / old.relative_to(RC1)
            target.parent.mkdir(parents=True, exist_ok=True)
            if not target.exists():
                if old.suffix in ['.sv', '.v', '.fdc', '.scf']:
                    text = rc.rtl_text(old).replace(RC1.as_posix(), OUT.as_posix())
                    target.write_text(text, encoding='utf-8')
                else:
                    shutil.copy2(old, target)
            row.update(path=str(target), sha256=c.sha(target), rc1_origin=str(old), rc1_sha256=c.sha(old))
            records.append(row)
    names = {Path(v['path']).name for v in manifest['inputs']}
    for name in ['vision_video32_reader.sv', 'vision_video_lease.sv', 'vision_detection_osd.sv']:
        if name in names:
            raise RuntimeError('new module already present in RC1')
        p = OUT / 'source' / name
        manifest['inputs'].append({'kind': 'design', 'path': str(p), 'sha256': c.sha(p),
                                   'origin': str(HERE / name), 'origin_sha256': c.sha(HERE / name)})
        at = script.index('add_constraint ')
        script = script[:at] + 'add_design {' + p.as_posix() + '} -library work\n' + script[at:]
    tested = {Path(p).name: Path(p) for p in joint['source_sha256'] if p.endswith(('.v', '.sv'))}
    functional_identity = []
    for row in manifest['inputs']:
        target = Path(row['path'])
        if target.name in tested:
            text = rc.rtl_text(target).replace(OUT.as_posix(), RC1.as_posix())
            if rc.normalized(text) != rc.normalized(rc.rtl_text(tested[target.name])):
                raise RuntimeError('RC2 differs from joint-tested functional RTL: ' + target.name)
            functional_identity.append(target.name)
    # Firmware is an independent input snapshot, never the old RC1 application.
    firmware = OUT / 'firmware'
    firmware.mkdir()
    joint_folder = OUT.parent / 'cpu_joint_r2'
    for name in ['npu_service.c', 'build.sh']:
        shutil.copy2(joint_folder / 'firmware' / name, firmware / name)
    build_path = firmware / 'build.sh'
    build = build_path.read_text().replace(
        (joint_folder / 'firmware/npu_service.c').as_posix().replace('A:/', '/mnt/a/'),
        (firmware / 'npu_service.c').as_posix().replace('A:/', '/mnt/a/'))
    if (joint_folder / 'firmware/npu_service.c').as_posix().replace('A:/', '/mnt/a/') in build:
        raise RuntimeError('firmware build still depends on the joint source')
    build_path.write_bytes(build.replace('\r\n', '\n').encode())
    shutil.copytree(joint_folder / 'firmware/image', firmware / 'qualified_video_golden')
    manifest['firmware'] = [{'path': str(p), 'sha256': c.sha(p), 'bytes': p.stat().st_size}
        for p in firmware.rglob('*') if p.is_file()]
    manifest['protected'][str(RC1 / 'MANIFEST.json')] = c.sha(RC1 / 'MANIFEST.json')
    rc1 = c.read(RC1 / 'RESULT.json')
    for artifact in rc1['artifacts']:
        if artifact['path'].endswith('.adf'):
            if c.sha(artifact['path']) != artifact['sha256']:
                raise RuntimeError('RC1 physical database changed')
            manifest['protected'][artifact['path']] = artifact['sha256']
    manifest.update(baseline_resources=rc1['resources'], baseline_placement=rc1['placement'],
        qualification={'joint': str(c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_JOINT.json'),
                       'joint_sha256': c.sha(c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_JOINT.json'),
                       'components': component, 'scope': joint['scope']},
        source_commit=subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=c.REPO, text=True).strip(),
        endpoint_mmio_id='50313704', physical_qualification='NOT_INHERITED_FROM_RC1',
        firmware_qualification='THREE_FRAME_DIAGNOSTIC_APP_ENTRY_SIM_ONLY_WEIGHTS_NOT_PRODUCTION_CAMERA_SD_APPLICATION')
    manifest['new_joint_functional_identity'] = functional_identity
    (OUT / 'synth.tcl').write_text(script)
    manifest['synthesis_script_sha256'] = c.sha(OUT / 'synth.tcl')
    c.write(OUT / 'MANIFEST.json', manifest)
    c.write(EVIDENCE / 'MANIFEST.json', manifest)
    result = {'status': 'PREPARED', 'manifest_sha256': c.sha(OUT / 'MANIFEST.json'),
        'stages': {'directed': {tool: {'status': 'PASS', 'component_evidence': component,
                    'joint_sha256': manifest['qualification']['joint_sha256']} for tool in ['modelsim', 'verilator']}},
        'qualification_note': 'Two-tool components plus new real-CPU Graph74 joint run, not two-tool complete-SoC simulation.',
        'rc1_preserved': True}
    c.write(OUT / 'RESULT.json', result)
    c.write(EVIDENCE / 'RESULT.json', result)
    print('RC2_SNAPSHOT_READY_NO_PHYSICAL_QUALIFICATION')


def map_constraints():
    rc.map_constraints()
    # Add only the new four-phase handshakes and stable bundled metadata.
    from scf_generate import primitives
    leaf = primitives(Path(c.read(OUT / 'RESULT.json')['vm']['path']))
    result = c.read(EVIDENCE / 'MAP_CONSTRAINTS.json')
    path = Path(result['path'])
    lines = []
    def regs(prefix, stem, bit=None):
        values = [p for p, kind in leaf if p.startswith(prefix + '/') and '/' not in p[len(prefix) + 1:]
            and kind.startswith('GTP_DFF') and re.match(re.escape(stem) + r'(?:\[|_vname$|$)', p.rsplit('/', 1)[1])]
        if bit is not None:
            values = [p for p in values if p.endswith('[' + str(bit) + ']')]
        return [p[:-6] if p.endswith('_vname') else p for p in values]
    def add(label, sources, sinks, skew=False):
        if not sources or not sinks:
            raise RuntimeError('empty new RC2 mapped boundary: ' + label)
        a = '[get_cells {' + ' '.join(sources) + '}]'
        b = '[get_pins {' + ' '.join(p + '/D' for p in sinks) + '}]'
        lines.append('set_max_delay -datapath_only 8.0 -from ' + a + ' -to ' + b)
        lines.append('set_false_path -hold -from ' + a + ' -to ' + b)
        if skew:
            lines.append('set_max_skew 8.0 -from ' + a + ' -to ' + b)
        result['groups'].append({'boundary': label, 'sources': sources, 'destinations': sinks,
                                  'bound_ns': 8.0, 'skew': skew,
                                  'contract': 'Four-phase level handshake or immutable owned bundle; all second synchronizer stages remain timed.'})
    prefix = 'u_video_lease'
    for source, sink in [('request_n', 'request_u'), ('release_n', 'release_u'), ('pause_ui', 'pause_p'),
                         ('offer_ui', 'offer_n'), ('fault_ui', 'fault_n')]:
        add(prefix + '/' + source, regs(prefix, source), regs(prefix, sink, 0))
    add(prefix + '/parser_quiet', regs('u_pc_w0_admission', 'slot_available') +
        regs('u_pc_w0_admission', 'incomplete_frame') + regs('u_pc_w0_admission', 'abort_pending') + regs(prefix, 'pause_p', 1),
        regs(prefix, 'quiet_u', 0))
    add(prefix + '/stable_frame_bundle', regs(prefix, 'offer_base') + regs(prefix, 'offer_id'),
        regs(prefix, 'frame_base') + regs(prefix, 'frame_id'), True)
    prefix = 'u_detection_osd'
    for source, sink in [('request', 'request_p'), ('ack_p', 'ack_n')]:
        add(prefix + '/' + source, regs(prefix, source), regs(prefix, sink, 0))
    add(prefix + '/stable_detection_bundle', regs(prefix, 'stage') + regs(prefix, 'stage_id') + regs(prefix, 'stage_count'),
        regs(prefix, 'active_boxes') + regs(prefix, 'displayed_frame_id') + regs(prefix, 'active_count'), True)
    path.write_text(path.read_text() + '\n# RC2 owned video/display boundaries.\n' + '\n'.join(lines) + '\n')
    (OUT / 'constraints/video_boundary.fdc').write_text(
        '# New RC2 proven handshakes/owned bundles; exact surviving FFs, no RAM aliases.\n' + '\n'.join(lines) + '\n')
    result['constraint_count'] += len(lines)
    result['sha256'] = c.sha(path)
    c.write(EVIDENCE / 'MAP_CONSTRAINTS.json', result)
    print('RC2_NEW_BOUNDARIES_ADDED', len(lines))


def sta(collect_only=False):
    rc.sta(collect_only=collect_only, extra_skew_ns=(8.0, 8.0))
    import timing
    result = c.read(EVIDENCE / 'TIMING.json')
    root = Path(result['database_root'])
    groups = [v for v in c.read(EVIDENCE / 'MAP_CONSTRAINTS.json')['groups']
              if v['boundary'].startswith(('u_video_lease/', 'u_detection_osd/'))]
    coverage = {}
    for corner in ['slow', 'fast']:
        rows = timing.tables(root / ('exception_report_' + corner + '_set_max_delay_setup.db'))[0]['rows']
        found = {}
        for group in groups:
            paths = [v for v in rows if any(v['Start Point'].startswith(p + '/') for p in group['sources'])
                     and any(v['End Point'].startswith(p + '/') for p in group['destinations'])]
            if not paths or any(float(v['Slack']) < 0 for v in paths):
                rc.persist(dict(c.read(OUT / 'RESULT.json'), status='FAIL_RC2_NEW_CDC_COVERAGE'))
                raise RuntimeError('new actual reported CDC missing/failing: ' + corner + '/' + group['boundary'])
            found[group['boundary']] = paths
        coverage[corner] = found
    c.write(EVIDENCE / 'VIDEO_CDC_COVERAGE.json', {
        'status': 'PASS_REPORTED_NEW_HANDSHAKES_AND_OWNED_BUNDLES_NOT_EXTERNAL_IO_SIGNOFF',
        'coverage': coverage, 'constraints_sha256': c.sha(OUT / 'constraints/video_boundary.fdc'),
        'limits': 'Reported path coverage capped at100 per pair, not a census of all FF bits; raw timing databases retained. Stage2, same-domain data paths and reset recovery remain timed.'})
    print('RC2_REPORTED_VIDEO_CDC_COVERAGE_PASS')


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage', choices=['prepare', 'synth', 'map_constraints', 'dev_map', 'place', 'route', 'route_optimize', 'sta', 'collect_sta', 'verify'])
    a = p.parse_args()
    if a.stage == 'prepare':
        prepare()
    else:
        configure()
        if a.stage == 'synth':
            rc.synth()
        elif a.stage == 'map_constraints':
            map_constraints()
        elif a.stage in ['dev_map', 'place', 'route', 'route_optimize']:
            rc.physical(a.stage)
        elif a.stage == 'sta':
            sta()
        elif a.stage == 'collect_sta':
            sta(collect_only=True)
        else:
            rc.check_locked()
            print('RC2_SOURCES_AND_PROTECTED_RC1_HASHES_UNCHANGED')
