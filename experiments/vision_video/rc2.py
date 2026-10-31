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
from implementation import no_other_heavy as windows_no_other_heavy

RC1 = rc.OUT
OUT = c.OUT.parent / 'vision_video_r1/rc2'
EVIDENCE = c.REPO / 'evidence/C10_VIDEO_RC2_20261031'
BASE_BOUNDARIES = list(rc.BOUNDARIES)


def no_other_heavy():
    windows_no_other_heavy()
    processes = subprocess.check_output(['wsl', '-d', 'Ubuntu-A', '--', 'ps', '-eo', 'pid,comm'],
        stderr=subprocess.PIPE).decode(errors='replace')
    active = [line for line in processes.splitlines() if re.search(r'\s(?:sim|Vtb\S*|verilator_bin|cc1plus)$', line)]
    if active:
        raise RuntimeError('active Linux simulation/build; preserve single-heavy-task rule: ' + '; '.join(active))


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
            if target.exists() and str(target) not in deltas['inputs']:
                expected = rc.rtl_text(old).replace(RC1.as_posix(), OUT.as_posix()) if old.suffix in ['.sv', '.v', '.fdc', '.scf'] else None
                if (expected is not None and rc.rtl_text(target) != expected) or (expected is None and c.sha(target) != c.sha(old)):
                    raise RuntimeError('incomplete snapshot differs from its locked source: ' + str(target))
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
    firmware.mkdir(exist_ok=True)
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
    qualified = firmware / 'qualified_video_golden'
    qualified.mkdir(exist_ok=True)
    for origin in (joint_folder / 'firmware/image').iterdir():
        if origin.suffix not in ['.elf', '.bin', '.json', '.memh', '.map'] or not origin.is_file():
            continue
        target = qualified / origin.name
        if target.exists() and c.sha(target) != c.sha(origin):
            raise RuntimeError('previously copied firmware changed: ' + origin.name)
        if not target.exists():
            shutil.copy2(origin, target)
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
    no_other_heavy()
    routed = c.read(EVIDENCE / 'ROUTED_VIDEO_CONSTRAINTS.json')
    path = OUT / 'constraints/video_boundary_routed.fdc'
    if c.sha(path) != routed['sha256']:
        raise RuntimeError('routed video constraints changed')
    rc.BOUNDARIES = BASE_BOUNDARIES + [path.name]
    rc.sta(collect_only=collect_only, extra_skew_ns=(8.0, 8.0),
           report_folder='explicit_sta_routed_names', failure_record='STA_ROUTED_ENTRY_FAILURE.json')
    import timing
    result = c.read(EVIDENCE / 'TIMING.json')
    root = Path(result['database_root'])
    groups = routed['groups']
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
        'coverage': coverage, 'constraints_sha256': c.sha(path),
        'limits': 'Reported path coverage capped at100 per pair, not a census of all FF bits; raw timing databases retained. Stage2, same-domain data paths and reset recovery remain timed.'})
    print('RC2_REPORTED_VIDEO_CDC_COVERAGE_PASS')


def routed_video_constraints():
    """Translate only existing video exceptions through the tool's own export."""
    no_other_heavy()
    rc.check_locked()
    folder = OUT / 'video_physical_export_fdc'
    for path, digest in c.read(folder / 'PROTECTED.json').items():
        if c.sha(path) != digest:
            raise RuntimeError('read-only export physical identity changed')
    original = [v for v in c.read(EVIDENCE / 'MAP_CONSTRAINTS.json')['groups']
                if v['boundary'].startswith(('u_video_lease/', 'u_detection_osd/'))]
    rows = []
    for line in (folder / 'effective.fdc').read_text().splitlines():
        match = re.fullmatch(r'#?(set_(?:max_delay|max_skew|false_path) .*?)', line)
        if match and re.search(r'u_video_lease/|u_detection_osd/', line):
            text = match.group(1)
            pins = re.findall(r'\[get_pins \{([^}]+)\}\]', text)
            if len(pins) != 2 or '-from' not in text or '-to' not in text:
                raise RuntimeError('unexpected effective video exception shape')
            source, sink = [v.split() for v in pins]
            if any(not p.endswith('/CLK') for p in source) or any(not p.endswith('/D') for p in sink):
                raise RuntimeError('unexpected physical FF endpoint')
            rows.append((text, source, sink))
    if len(original) != 10 or len(rows) != 22:
        raise RuntimeError('missing/extra exported video boundary')
    groups = []
    selected = []
    for group in original:
        def canonical(pin):
            return re.sub(r'/opit_[^/]+/(?:CLK|D)$', '', pin)
        matching = [(text, src, dst) for text, src, dst in rows
                    if set(map(canonical, src)) == set(group['sources'])
                    and set(map(canonical, dst)) == set(group['destinations'])]
        expected = 3 if group['skew'] else 2
        kinds = {text.split()[0] for text, _, _ in matching}
        if len(matching) != expected or kinds != ({'set_max_delay', 'set_false_path', 'set_max_skew'}
                                                if group['skew'] else {'set_max_delay', 'set_false_path'}):
            raise RuntimeError('export changed boundary endpoint census: ' + group['boundary'])
        for text, _, _ in matching:
            if text.startswith('set_false_path'):
                if '-hold' not in text or '-setup' in text:
                    raise RuntimeError('not the original hold-only exception')
            elif not re.search(r'\{8\}', text):
                raise RuntimeError('changed boundary budget')
            selected.append(text)
        _, src, dst = matching[0]
        groups.append(dict(group, sources=[p.rsplit('/', 1)[0] for p in src],
                           destinations=[p.rsplit('/', 1)[0] for p in dst]))
    target = OUT / 'constraints/video_boundary_routed.fdc'
    if target.exists():
        raise RuntimeError('preserve existing routed-name snapshot')
    target.write_text('# Exact original 8ns video contracts, mapped by PDS routed-ADF export.\n'
                      + '\n'.join(selected) + '\n')
    c.write(EVIDENCE / 'ROUTED_VIDEO_CONSTRAINTS.json', {
        'status': 'PASS_EXACT_ENDPOINT_BUDGET_AND_EXCEPTION_IDENTITY', 'path': str(target),
        'sha256': c.sha(target), 'groups': groups,
        'export_sha256': c.sha(folder / 'effective.fdc'),
        'original_map_sha256': c.sha(EVIDENCE / 'MAP_CONSTRAINTS.json'),
        'physical_identity': c.read(folder / 'PROTECTED.json'),
        'scope': 'Read-only timing name translation. Original constraints, netlist, placement and route untouched; not STA PASS.'})
    print('ROUTED_VIDEO_EXACT_CONTRACTS', len(groups), len(selected))


def delivery():
    """Read-only qualification/index; never launch or inherit an EDA result."""
    no_other_heavy()
    rc.check_locked()
    physical = c.read(EVIDENCE / 'RESULT.json')
    if physical['status'] != 'PASS_ROUTE_REPORTED_STA_IO_DRC_PENDING':
        raise RuntimeError('RC2 internal physical qualification incomplete')
    records = {}
    for label, path in [('joint', c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_HDMI_JOINT_r2.json'),
                        ('continuous', c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_HDMI_CONTINUOUS.json')]:
        record = c.read(path)
        if record['status'] != 'PASS_REAL_CPU_VIDEO_GRAPH74_ACTUAL_HDMI_R0_OSD' or not record.get('source_and_workload_hashes_rechecked'):
            raise RuntimeError('same-run functional gate incomplete: ' + label)
        for p, digest in record['source_sha256'].items():
            if c.sha(p) != digest:
                raise RuntimeError('qualified functional input changed')
        critical = ['vision_soc_endpoint.sv', 'p125_unified_tagged_read_engine.sv', 'p125_mirror_writeback.sv',
                    'vision_video32_reader.sv', 'vision_video_lease.sv', 'vision_detection_osd.sv',
                    'DMA4DDR_ctrl_v1.v', 'hdmi_readout.sv']
        identity = {}
        for name in critical:
            actual = [Path(p) for p in record['source_sha256'] if Path(p).name == name]
            if len(actual) != 1 or c.sha(actual[0]) != c.sha(OUT / 'source' / name):
                raise RuntimeError('functional/physical source identity mismatch: ' + name)
            identity[name] = c.sha(actual[0])
        records[label] = {'path': str(path), 'sha256': c.sha(path), 'counters': record['counters'],
                          'firmware_sha256': record['firmware_sha256'], 'functional_rc2_identity': identity}
    for item in physical['artifacts']:
        if c.sha(item['path']) != item['sha256']:
            raise RuntimeError('physical result changed')
    inputs = [EVIDENCE / name for name in ['MANIFEST.json', 'RESULT.json', 'BOOT_INIT.json', 'TIMING.json',
              'ROUTED_VIDEO_CONSTRAINTS.json', 'CONSTRAINT_COVERAGE.json', 'VIDEO_CDC_COVERAGE.json',
              'BOARD_IO_CONTRACTS.json', 'HDMI_PHASE_AUDIT.json']]
    phase = c.read(EVIDENCE / 'HDMI_PHASE_AUDIT.json')
    if not phase['protected_inputs_unchanged'] or phase['physical_mutation']:
        raise RuntimeError('IO audit mutated original physical inputs')
    for item in ['BOARD_IO_CONTRACTS.json', 'HDMI_PHASE_AUDIT.json']:
        audit = c.read(EVIDENCE / item)
        for path, digest in audit.get('input_sha256', audit.get('source_sha256', {})).items():
            if c.sha(path) != digest:
                raise RuntimeError('IO audit source changed: ' + path)
    inputs += [c.REPO / 'evidence/C10_VIDEO_DDR_20261031' / name for name in
               ['CONTINUOUS_FIRMWARE.json', 'OPEN_DELIVERY_CONTRACTS.json']]
    cleanup = []
    removed_paths = set()
    for name in ['EXPERIMENT_CLEANUP_REPORT.json', 'EXPERIMENT_CLEANUP_REPORT_SCANOUT.json', 'EXPERIMENT_CLEANUP_REPORT_REARM.json']:
        path = c.REPO / 'evidence/C10_VIDEO_DDR_20261031' / name
        ledger = c.read(path)
        if ledger['status'] != 'COMPLETED_WHITELIST_FILE_CLEANUP' or len(ledger['removed']) != ledger['removed_count'] or sum(v['bytes'] for v in ledger['removed']) != ledger['freed_file_bytes']:
            raise RuntimeError('cleanup census mismatch')
        for item in ledger['removed']:
            p = item['path'].lower()
            if p in removed_paths or Path(item['path']).exists():
                raise RuntimeError('duplicate/regenerated cleanup item')
            removed_paths.add(p)
        for item in ledger['retained_proof']:
            if c.sha(item['path']) != item['sha256']:
                raise RuntimeError('cleanup retained evidence changed')
        cleanup.append({'path': str(path), 'sha256': c.sha(path), 'removed_count': ledger['removed_count'],
                        'freed_file_bytes': ledger['freed_file_bytes']})
    c.write(EVIDENCE / 'EXPERIMENT_CLEANUP_REPORT.json', {
        'status': 'PASS_RECONCILED_FILE_LEDGER_NO_ADDITIONAL_DELETION', 'reports': cleanup,
        'removed_count': sum(v['removed_count'] for v in cleanup),
        'freed_file_bytes': sum(v['freed_file_bytes'] for v in cleanup),
        'retained': 'All RC1/RC2 physical databases/source/ROM/firmware/Golden/logs; current/reusable Verilator builds; Frozen V1/CPU175/main/Git/Codex/board assets.',
        'note': 'Per-file SHA/path/size and disk free before/after are in the three immutable ledgers. Logical deleted bytes are exact; free-volume changes also include concurrent generated output.'})
    c.write(EVIDENCE / 'DELIVERY.json', {
        'status': 'KEEP_VIDEO_RC2_ROUTED_INTERNAL_REPORTED_STA_AND_SAME_RUN_CPU_R0_HDMI; EXTERNAL_IO_DRC_SD_JOINT_FACE_BOARD_OPEN',
        'resources': physical['resources'], 'placement': physical['placement'],
        'route_nets': physical['route_success_counts'], 'unrouted_overused': physical['route_final_unrouted_overused'],
        'qualification': records, 'evidence_sha256': {str(p): c.sha(p) for p in inputs},
        'physical_adf': [v for v in physical['artifacts'] if v['path'].endswith('.adf')],
        'external_io': {'status': 'NOT_SIGNED_OFF', 'hdmi_phase': phase['status'],
                        'actual_phase_path_coverage': phase['actual_phase_external_sta'],
                        'other_blocks': ['RGMII_TX_OUTPUT_CONTRACT', 'MATCHING_BOARD_PCB_AND_PARTS', 'SD_INPUT_AND_CMD_CONTRACT', 'INDEPENDENT_DRC']},
        'rc1_preserved': True, 'bitstream': 'NOT_GENERATED', 'board': 'NOT_AUTHORIZED_NOT_RUN',
        'limits': 'Static model weights SIM_ONLY; actual W0/AXI DDR/R0/HDMI RTL and real D750/FreeRTOS post records in one execution. CAM0 Ethernet transport and DDR PHY are not modeled here. Original reference image has full numeric Golden; RGB565/zero have independent preprocessing oracle and compute response/protocol qualification only. SD-required continuous binary is build-only; no same-run SD/Full74 claim.',
        'next_delivery': 'First resolve HDMI implemented-clock/constraint mismatch and require actual27 endpoint Slow/Fast coverage in an isolated timing clone; preserve RC2. Close RGMII TX/board/SD contracts and independent DRC before any matching bitstream. Same-run SD/Full74, Boot-to-application, CAM0 transport and final face model remain separate functional gates.'})
    print('RC2_DELIVERY_QUALIFICATIONS_AND_CLEANUP_RECONCILED_NO_EDA')


def query_video_names(all_pins=False, data_inputs=False, all_ports=False):
    no_other_heavy()
    rc.check_locked()
    folder = OUT / ('video_port_query' if all_ports else 'video_input_query' if data_inputs else 'video_pin_query' if all_pins else 'video_name_query')
    folder.mkdir(exist_ok=False)
    script = folder / 'query.tcl'
    commands = ('puts "LEASE_ALL_PORTS=[get_pins *u_video_lease/*]"\n'
                'puts "OSD_ALL_PORTS=[get_pins *u_detection_osd/*]"\n'
                'puts "ADMISSION_ALL_PORTS=[get_pins *u_pc_w0_admission/*]"\n') if all_ports else (
        'puts "LEASE_ALL_INPUTS=[get_pins *u_video_lease/*/D*]"\n'
                'puts "OSD_ALL_INPUTS=[get_pins *u_detection_osd/*/D*]"\n'
                'puts "ADMISSION_ALL_INPUTS=[get_pins *u_pc_w0_admission/*/D*]"\n') if data_inputs else (
        'puts "LEASE_ALL_D=[get_pins *u_video_lease/*/D]"\n'
                'puts "OSD_ALL_D=[get_pins *u_detection_osd/*/D]"\n'
                'puts "ADMISSION_ALL_D=[get_pins *u_pc_w0_admission/*/D]"\n') if all_pins else (
        'puts "LEASE_REQUEST_CELLS=[get_cells *u_video_lease/request*]"\n'
        'puts "LEASE_REQUEST_PINS=[get_pins *u_video_lease/request*/D*]"\n'
        'puts "OSD_REQUEST_CELLS=[get_cells *u_detection_osd/request*]"\n'
        'puts "OSD_REQUEST_PINS=[get_pins *u_detection_osd/request*/D*]"\n')
    script.write_text('open_project {' + rc.PROJECT.as_posix() + '}\nopen_design -action route_optimize\n' + commands +
        'puts "VIDEO_NAME_QUERY_COMPLETE"\nexit\n')
    result = c.step(folder, 'query', [c.PDS, '-file', script], 120)
    if result['exit_code'] or 'VIDEO_NAME_QUERY_COMPLETE' not in (folder / 'query.log').read_text():
        raise RuntimeError('preserve read-only query failure')
    rc.check_locked()
    print('VIDEO_NAME_QUERY_COMPLETE')


def export_video_physical(repair_format=False):
    no_other_heavy()
    rc.check_locked()
    row = c.read(OUT / 'RESULT.json')
    protected = {v['path']: v['sha256'] for v in row['artifacts']}
    protected[str(rc.PROJECT)] = c.sha(rc.PROJECT)
    folder = OUT / ('video_physical_export_fdc' if repair_format else 'video_physical_export')
    folder.mkdir(exist_ok=False)
    script = folder / 'export.tcl'
    commands = ['open_project {' + rc.PROJECT.as_posix() + '}', 'open_design -action route_optimize',
        'export_timing_constraint -file {' + (folder / ('effective.fdc' if repair_format else 'effective.sdc')).as_posix() + '}']
    for module in ['u_video_lease', 'u_detection_osd', 'u_pc_w0_admission']:
        commands += ['generate_constraint -file {' + (folder / (module + '.pcf')).as_posix() + '} -logic -detail -module_inst ' + module,
            'puts "PHYSICAL_CELLS_' + module + '=[get_cells *' + module + '/*]"']
    commands += ['help get_cells', 'help get_pins', 'puts "VIDEO_PHYSICAL_EXPORT_COMPLETE"', 'exit']
    script.write_text('\n'.join(commands) + '\n')
    result = c.step(folder, 'export', [c.PDS, '-file', script], 180)
    if result['exit_code'] or 'VIDEO_PHYSICAL_EXPORT_COMPLETE' not in (folder / 'export.log').read_text():
        raise RuntimeError('preserve physical export failure')
    for path, digest in protected.items():
        if c.sha(path) != digest:
            raise RuntimeError('read-only export changed physical database')
    c.write(folder / 'PROTECTED.json', protected)
    rc.check_locked()
    print('VIDEO_PHYSICAL_EXPORT_COMPLETE_NO_FLOW_OR_SAVE')


def repair_bundle_map():
    no_other_heavy()
    rc.check_locked()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != 'PASS_DEV_MAP' or 'bundle_map' in row['stages']:
        raise RuntimeError('bundle correction only before the first Place')
    mapped = c.read(EVIDENCE / 'MAP_CONSTRAINTS.json')
    group = next(v for v in mapped['groups'] if v['boundary'] == 'u_video_lease/stable_frame_bundle')
    if len(group['sources']) != 2 or len(group['destinations']) != 34:
        raise RuntimeError('not the diagnosed offer_id/last_id synthesis merge')
    text = rc.rtl_text(row['vm']['path'])
    module = re.search(r'(?ms)^module vision_video_lease\b.*?^endmodule', text).group()
    drivers = re.findall(r'GTP_DFF\w*\s*#\([^;]*?\)\s*\\frame_id\[(\d+)\]\s*\((.*?)\);', module, re.S)
    if len(drivers) != 32 or any('.D (last_id[' + bit + '])' not in ports for bit, ports in drivers):
        raise RuntimeError('actual frame_id D pins do not prove the expected last_id merge')
    from scf_generate import primitives
    sources = ['u_video_lease/last_id[' + str(bit) + ']' for bit in range(32)]
    leaf = {p for p, kind in primitives(Path(row['vm']['path'])) if kind.startswith('GTP_DFF')}
    if any(p not in leaf for p in sources):
        raise RuntimeError('surviving canonical last_id FF missing')
    archive = OUT / 'first_map_before_bundle_alias_fix'
    archive.mkdir(exist_ok=False)
    for source in [OUT / 'dev_map.log', OUT / 'dev_map.json', OUT / 'RESULT.json',
                   EVIDENCE / 'MAP_CONSTRAINTS.json', OUT / 'constraints/exact_synth.scf',
                   OUT / 'prj_tasks/pnr_1/device_map/constraint_check.ccr']:
        shutil.copy2(source, archive / source.name)
    artifacts = []
    for artifact in row['artifacts']:
        source = Path(artifact['path'])
        target = archive / source.name
        shutil.copy2(source, target)
        if c.sha(target) != artifact['sha256']:
            raise RuntimeError('first Map archive hash changed')
        artifacts.append(dict(artifact, archive=str(target)))
    old = '[get_cells {' + ' '.join(group['sources']) + '}]'
    group['sources'] += sources
    new = '[get_cells {' + ' '.join(group['sources']) + '}]'
    for path in [Path(mapped['path']), OUT / 'constraints/video_boundary.fdc']:
        content = path.read_text()
        if content.count(old) != 3:
            raise RuntimeError('unexpected stable bundle constraint shape')
        path.write_text(content.replace(old, new))
    group['canonical_merge'] = '32 actual frame_id D pins connect to last_id Q; offer_id was eliminated as redundant.'
    mapped['sha256'] = c.sha(mapped['path'])
    c.write(EVIDENCE / 'MAP_CONSTRAINTS.json', mapped)
    script = OUT / 'bundle_map.tcl'
    script.write_text('open_project {' + rc.PROJECT.as_posix() + '}\n'
        'clean -action [get_actions dev_map -of_objects [get_tasks pnr_1]]\n'
        'launch_tasks [get_tasks pnr_1] -to_action dev_map\n'
        'if {[catch {wait_on_tasks [get_tasks pnr_1] -to_action dev_map -timeout 5} message]} {catch {stop_flow -all}; save_project; exit 2}\n'
        'save_project\nputs "RC2_BUNDLE_MAP_COMPLETE"\nexit\n')
    row['status'] = 'RUNNING_BUNDLE_MAP_CORRECTION'
    rc.persist(row)
    step = c.step(OUT, 'bundle_map', [c.PDS, '-file', script], 360)
    log = (OUT / 'bundle_map.log').read_text(errors='replace')
    report = OUT / 'prj_tasks/pnr_1/device_map/constraint_check.ccr'
    expected = 'Found 0 error(s), 0 critical warning(s), 0 warning(s), out of %d constraint(s)' % mapped['constraint_count']
    from implementation import states
    valid = not step['exit_code'] and states(rc.PROJECT).get('Device Map') == 'OK' and expected in report.read_text()
    valid = valid and 'RC2_BUNDLE_MAP_COMPLETE' in log and not re.search(r'(?m)^E:|Executing\s*:\s*(compile|synthesize)\s', log)
    row['stages']['bundle_map'] = dict(step, original_artifacts=artifacts,
        change='Only exact mapped first-stage/owned-bundle constraints; no RTL, synthesis, Seed or Place change.',
        constraint_check_sha256=c.sha(report), constraint_sha256=mapped['sha256'])
    row['status'] = 'PASS_DEV_MAP' if valid else 'FAIL_BUNDLE_MAP_CORRECTION'
    row['artifacts'] = [{'path': str(p), 'sha256': c.sha(p), 'bytes': p.stat().st_size}
        for p in (OUT / 'prj_tasks/pnr_1').rglob('*') if p.is_file() and p.suffix in ['.adf', '.prt', '.plr', '.cgs', '.dmr', '.ror']]
    rc.persist(row)
    rc.check_locked()
    if not valid:
        raise RuntimeError('preserve the exact correction failure')
    print('RC2_BUNDLE_MAP_COMPLETE_ACTUAL_32BIT_FRAME_ID_COVERED')


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage', choices=['prepare', 'synth', 'map_constraints', 'repair_bundle_map', 'query_video_names', 'query_video_pins', 'query_video_inputs', 'query_video_ports', 'export_video_physical', 'export_video_physical_fdc', 'routed_video_constraints', 'delivery', 'dev_map', 'place', 'route', 'route_optimize', 'sta', 'collect_sta', 'verify'])
    a = p.parse_args()
    if a.stage == 'prepare':
        prepare()
    else:
        configure()
        if a.stage == 'synth':
            rc.synth()
        elif a.stage == 'map_constraints':
            map_constraints()
        elif a.stage == 'repair_bundle_map':
            repair_bundle_map()
        elif a.stage == 'query_video_names':
            query_video_names()
        elif a.stage == 'query_video_pins':
            query_video_names(all_pins=True)
        elif a.stage == 'query_video_inputs':
            query_video_names(data_inputs=True)
        elif a.stage == 'query_video_ports':
            query_video_names(all_ports=True)
        elif a.stage == 'export_video_physical':
            export_video_physical()
        elif a.stage == 'export_video_physical_fdc':
            export_video_physical(repair_format=True)
        elif a.stage == 'routed_video_constraints':
            routed_video_constraints()
        elif a.stage == 'delivery':
            delivery()
        elif a.stage in ['dev_map', 'place', 'route', 'route_optimize']:
            no_other_heavy()
            rc.physical(a.stage)
        elif a.stage == 'sta':
            sta()
        elif a.stage == 'collect_sta':
            sta(collect_only=True)
        else:
            rc.check_locked()
            print('RC2_SOURCES_AND_PROTECTED_RC1_HASHES_UNCHANGED')
