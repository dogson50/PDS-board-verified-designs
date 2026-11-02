"""One evidence-driven timing repair using the existing Seed5/decon1 placement."""
import argparse
import copy
import re
import shutil
import xml.etree.ElementTree as ET
from pathlib import Path

import video_diag_impl as b

c, rc, d = b.c, b.rc, b.d
PARENT = b.OUT
OUT = PARENT / 'timing_repair_r1'
PARENT_EVIDENCE = b.EVIDENCE
EVIDENCE = PARENT_EVIDENCE / 'timing_repair_r1'
PROJECT = OUT / 'capacity_soc.pds'


def save(row):
    c.write(OUT / 'RESULT.json', row)
    c.write(EVIDENCE / 'RESULT.json', row)


def check():
    b.configure()
    rc.check_locked()
    manifest = c.read(OUT / 'REPAIR.json')
    incident = c.read(OUT / 'OUTPUT_PATH_INCIDENT.json') if (OUT / 'OUTPUT_PATH_INCIDENT.json').exists() else {}
    for path, digest in manifest['protected'].items():
        if path in incident.get('unrecoverable_originals', {}):
            if Path(path).exists():
                raise RuntimeError('missing original must never be replaced with a different artifact')
            continue
        if c.sha(path) != digest:
            raise RuntimeError('repair changed protected input: ' + path)
    if incident:
        archive = incident['preserved_pre_hold_route']
        if c.sha(archive['path']) != archive['sha256']:
            raise RuntimeError('preserved original Route milestone changed')
    return manifest


def recover_output_paths():
    """Restore only byte-identical backups; never invent a missing ADF."""
    m = c.read(OUT / 'REPAIR.json')
    restored, missing = [], {}
    archive = PARENT / 'milestones/route_pre_hold.adf'
    if c.sha(archive) != 'b94180b7275846c1da3c9be807664089fde6f3e3633d909497bb1ba1c74fd5a7':
        raise RuntimeError('original routed milestone missing')
    for path, digest in m['protected'].items():
        target = Path(path)
        if target.exists():
            if c.sha(target) != digest:
                raise RuntimeError('changed original; do not overwrite')
            continue
        candidates = [target.parent / 'bak' / target.name, archive]
        match = next((v for v in candidates if v.is_file() and c.sha(v) == digest), None)
        if match:
            shutil.copy2(match, target)
            restored.append(dict(path=path, sha256=digest, origin=str(match)))
        else:
            missing[path] = digest
    expected = {c.TOP + suffix for suffix in ['_map.adf', '_plc.adf', '_pnr.adf']}
    if {Path(p).name for p in missing} != expected:
        raise RuntimeError('unexpected additional evidence loss')
    record = dict(status='RECOVERED_REPORTS_ROUTE_PRESERVED_THREE_ADFS_LOST',
        cause='First cloned project incorrectly absolutized output FILE entries. PDS DeviceMap '
              'cleaned prior downstream output paths; most reports moved to bak, three ADFs deleted.',
        restored=restored, unrecoverable_originals=missing,
        preserved_pre_hold_route=dict(path=str(archive), sha256=c.sha(archive)),
        original_sta_reports='All original timing DB SHA checked unchanged; no bitstream had been generated.',
        frozen_assets='Frozen RC2/RC1/V1/CPU175 unchanged. Incident affects this new diagnostic trial only.',
        correction='Output entries stay relative in clones. Next Router input is the preserved original '
                   'routed ADF, which contains this exact Seed5 placement; no reconstructed ADF is called original.')
    c.write(OUT / 'OUTPUT_PATH_INCIDENT.json', record)
    c.write(EVIDENCE / 'OUTPUT_PATH_INCIDENT.json', record)
    # Save the repair project output table now points only into its own workspace.
    tree = ET.parse(PROJECT)
    for member in tree.getroot().findall('members'):
        if member.get('category') in ['design_set', 'cons_set', 'pnr_cons_set']:
            continue
        for item in member.iter('item'):
            path = item.get('file', '')
            if path.startswith(PARENT.as_posix() + '/'):
                raise RuntimeError('repair still has foreign output references: ' + path)
    row = c.read(OUT / 'RESULT.json')
    row['output_path_incident_sha256'] = c.sha(OUT / 'OUTPUT_PATH_INCIDENT.json')
    row['placement_input'] = record['preserved_pre_hold_route']
    save(row)
    check()
    print('REPORTS_RESTORED_EXACT_ROUTE_ARCHIVE_PRESERVED', len(restored), len(missing), flush=True)


def collect_preflight():
    check()
    row = c.read(OUT / 'RESULT.json')
    log = rc.rtl_text(OUT / 'route.log')
    if row['status'] != 'RUNNING_ROUTE' or "Value 'performance' is not legal" not in log or 'Executing : route ' in log:
        raise RuntimeError('not the completed preflight rejection')
    step = c.read(OUT / 'route.json')
    if step['log_sha256'] != c.sha(OUT / 'route.log'):
        raise RuntimeError('preflight evidence changed')
    row['stages']['route'] = dict(step, status='FAIL_UNSUPPORTED_OPTION_BEFORE_ROUTER',
        script_sha256=c.sha(OUT / 'route.tcl'), router_launched=False,
        reason='This PGL200H tool entry accepts fast/normal only despite generic manual performance example.')
    row['status'] = 'FAIL_ROUTE'
    save(row)
    print('PREFLIGHT_REJECTION_ARCHIVED_NO_ROUTER_LAUNCHED', flush=True)


def query():
    check()
    folder = OUT / 'recovery_commands'
    folder.mkdir(exist_ok=False)
    path = folder / 'query.tcl'
    d.write(path, 'open_project {' + PROJECT.as_posix() + '}\n' +
        'puts "DESIGN_COMMANDS=[lsort [info commands *design*]]"\n' +
        '\n'.join('catch {help ' + name + '}' for name in
                  ['open_design', 'generate_constraint', 'save_design', 'write_adf', 'export_design']) +
        '\nputs "READ_ONLY_RECOVERY_COMMAND_QUERY_COMPLETE"\nexit\n')
    result = c.step(folder, 'query', [c.PDS, '-file', path], 60)
    check()
    print(result, flush=True)


def layout_export():
    check()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != 'FAIL_SUPPORTED_ROUTE' or 'Flow-0013' not in rc.rtl_text(OUT / 'supported_route.log'):
        raise RuntimeError('only recover the evidenced PLC-stage input rejection')
    folder = OUT / 'layout_recovery'
    folder.mkdir(exist_ok=False)
    archive = PARENT / 'milestones/route_pre_hold.adf'
    target = folder / 'fixed_layout.pcf'
    path = folder / 'export.tcl'
    d.write(path, 'open_project {' + PROJECT.as_posix() + '}\n'
        'generate_constraint -db {' + archive.as_posix() + '} -file {' + target.as_posix() +
        '} -logic -detail\nputs "EXACT_ROUTED_LAYOUT_EXPORT_COMPLETE"\nexit\n')
    result = c.step(folder, 'export', [c.PDS, '-file', path], 120)
    log = rc.rtl_text(folder / 'export.log')
    valid = not result['exit_code'] and target.exists() and not re.search(r'(?m)^E:', log)
    record = dict(status='EXPORTED_NOT_YET_PROVEN_COMPLETE' if valid else 'FAIL_LAYOUT_EXPORT',
        step=result, original_route_sha256=c.sha(archive),
        pcf=dict(path=str(target), sha256=c.sha(target) if target.exists() else None))
    c.write(folder / 'RESULT.json', record)
    c.write(EVIDENCE / 'LAYOUT_EXPORT.json', record)
    check()
    if not valid:
        raise RuntimeError('layout recovery exporter failed')
    print('ROUTED_LAYOUT_EXPORTED_NOT_YET_QUALIFIED', flush=True)


def snapshot_artifacts(label):
    folder = OUT / 'milestones' / label
    folder.mkdir(parents=True, exist_ok=False)
    saved = []
    for p in (OUT / 'prj_tasks/pnr_1').rglob('*'):
        if not p.is_file() or p.suffix not in ['.adf', '.prt', '.cgs', '.dmr', '.ror', '.plr']:
            continue
        target = folder / p.relative_to(OUT / 'prj_tasks/pnr_1')
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(p, target)
        if c.sha(target) != c.sha(p):
            raise RuntimeError('milestone copy mismatch')
        saved.append(dict(path=str(target), origin=str(p), sha256=c.sha(target)))
    c.write(folder / 'INDEX.json', saved)
    return saved


def query_payload():
    b.h.rc2.no_other_heavy()
    check()
    folder = OUT / 'physical_payload_query'
    folder.mkdir(exist_ok=False)
    entry = rc.rtl_text(OUT / 'explicit_sta_local_entry/export.tcl').split('export_timing_constraint')[0]
    path = folder / 'query.tcl'
    d.write(path, entry +
        'get_cells {*shared_reads/clients*.response_cdc/u_fifo/mem*}\n'
        'get_cells {*shared_reads/clients*.response_cdc/u_fifo/rd_data*}\n'
        'puts "PHYSICAL_PAYLOAD_QUERY_COMPLETE"\nexit\n')
    step = c.step(folder, 'query', [c.PDS, '-file', path], 120)
    log = rc.rtl_text(folder / 'query.log')
    fifo = 'g_npu.u_npu_endpoint/shared_reads/clients[4].response_cdc/u_fifo/'
    cells = sorted(set(re.findall(r'\bi:([^\s]+)', log)))
    ram = [p for p in cells if p.startswith(fifo + 'mem')]
    sink = [p for p in cells if p.startswith(fifo + 'rd_data')]
    if step['exit_code'] or not ram or not sink or 'PHYSICAL_PAYLOAD_QUERY_COMPLETE' not in log:
        raise RuntimeError('actual client4 payload query failed')
    c.write(EVIDENCE / 'PHYSICAL_PAYLOAD.json', dict(step=step, ram=ram, sink=sink,
        input_adf_sha256=c.sha(OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_pnr.adf'))))
    print('PHYSICAL_CLIENT4_PAYLOAD', len(ram), len(sink), flush=True)


def query_remainders():
    b.h.rc2.no_other_heavy()
    check()
    folder = OUT / 'physical_pointer_query'
    folder.mkdir(exist_ok=False)
    entry = rc.rtl_text(OUT / 'explicit_sta_local_entry/export.tcl').split('export_timing_constraint')[0]
    path = folder / 'query.tcl'
    d.write(path, entry +
        'get_pins {*shared_reads/clients*.response_cdc/u_fifo/*/CLK}\n'
        'get_pins {*shared_reads/clients*.response_cdc/u_fifo/*sync1*/D}\n'
        'puts "PHYSICAL_POINTER_QUERY_COMPLETE"\nexit\n')
    step = c.step(folder, 'query', [c.PDS, '-file', path], 120)
    log = rc.rtl_text(folder / 'query.log')
    c.write(EVIDENCE / 'POINTER_QUERY.json', dict(step=step,
        input_adf_sha256=c.sha(OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_pnr.adf'))))
    if step['exit_code'] or 'PHYSICAL_POINTER_QUERY_COMPLETE' not in log:
        raise RuntimeError('physical pointer query failed')
    print('PHYSICAL_POINTER_QUERY_COMPLETE', flush=True)


def report(repair_entry=False, local_entry=False, resume_export=False, physical_payload=False):
    b.h.rc2.no_other_heavy()
    check()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != ('FAIL_STA_ENTRY' if physical_payload else 'PASS_HOLD'):
        raise RuntimeError('new repair needs its own completed Route and Hold optimization')
    folder = OUT / ('explicit_sta_physical_payload' if physical_payload else
                    'explicit_sta_local_entry' if local_entry else
                    'explicit_sta_with_compile' if repair_entry else 'explicit_sta')
    if repair_entry and not resume_export and not physical_payload:
        failed = rc.rtl_text(OUT / 'explicit_sta/export.log')
        if 'COMPILE adf file is not found' not in failed or (OUT / 'explicit_sta/report.log').exists():
            raise RuntimeError('not the evidenced metadata-only export failure')
        reused = []
        for stage, filename in [('compile', c.TOP + '_comp.adf'),
                                ('synthesize', c.TOP + '_syn.adf'),
                                ('synthesize', c.TOP + '_syn.vm')]:
            origin = PARENT / 'prj_tasks/syn_1' / stage / filename
            target = OUT / origin.relative_to(PARENT)
            target.parent.mkdir(parents=True, exist_ok=True)
            if target.exists():
                if not local_entry or c.sha(target) != c.sha(origin):
                    raise RuntimeError('preserve existing metadata input')
            else:
                shutil.copy2(origin, target)
            if c.sha(target) != c.sha(origin):
                raise RuntimeError('same-synthesis metadata copy mismatch')
            reused.append(dict(path=str(target), origin=str(origin), sha256=c.sha(target)))
        c.write(EVIDENCE / ('STA_LOCAL_ENTRY_RECOVERY.json' if local_entry else 'STA_METADATA_ENTRY_RECOVERY.json'), dict(reused=reused,
            original_error='Flow-0011 COMPILE adf missing in isolated timing project',
            no_compile_synthesis_place_route_rerun=True))
    if not resume_export:
        folder.mkdir(exist_ok=physical_payload)
        if (folder / 'report.log').exists():
            raise RuntimeError('preserve prior report')
    protected = {v['path']: v['sha256'] for v in row['artifacts']}
    protected[str(PROJECT)] = c.sha(PROJECT)
    export = (OUT / 'explicit_sta_local_entry/effective.fdc' if physical_payload else folder / 'effective.fdc')
    script = folder / 'export.tcl'
    entry = 'open_project {' + PROJECT.as_posix() + '}\n'
    if local_entry:
        entry += ''.join('set_option -options {input_db_file {}} [get_actions ' + action +
                         ' -of_objects [get_tasks pnr_1]]\n' for action in ['dev_map', 'place', 'route_optimize'])
        entry += ('set_option -options {input_db_file {} input_place_db_file {}} '
                  '[get_actions route -of_objects [get_tasks pnr_1]]\n')
    entry += 'open_design -action route_optimize\n'
    export_text = (entry + 'export_timing_constraint -file {' + export.as_posix() + '}\n'
        'puts "REPAIR_PHYSICAL_EXPORT_COMPLETE"\nexit\n')
    if physical_payload:
        exported = c.read(OUT / 'explicit_sta_local_entry/export.json')
    elif resume_export:
        exported = c.read(folder / 'export.json')
        if (rc.rtl_text(script) != export_text or
                c.sha(folder / 'export.log') != exported['log_sha256'] or
                (folder / 'report.log').exists()):
            raise RuntimeError('only resume the unchanged successful export before first STA')
    else:
        d.write(script, export_text)
        exported = c.step(folder, 'export', [c.PDS, '-file', script], 180)
    if exported['exit_code'] or not export.exists():
        raise RuntimeError('physical constraint export failed')
    selected, video, diag = [], [], []
    for line in rc.rtl_text(export).splitlines():
        command = re.sub(r'\s+', ' ', line.lstrip('#')).strip()
        if not command.startswith(('set_max_delay ', 'set_max_skew ', 'set_false_path ')):
            continue
        if 'u_gmii_packet_cdc/overrun_sync' in command or 'clients[4].response_cdc/u_fifo/' in command:
            selected.append(command)
        elif command.startswith('set_false_path -to ') and 'u_video_diag/' in command:
            selected.append(command)
        elif 'u_video_diag/' in command:
            diag.append(command)
        elif 'u_video_lease/' in command or 'u_detection_osd/' in command:
            video.append(command)
    if len(selected) != 9:
        raise RuntimeError('exported pointer/status/reset constraints not9: ' + str(len(selected)))
    # Map accepts synth RAM aliases; routed STA requires the actual RAM leaves.
    # Use the same payload ownership contract as the other native response FIFOs.
    fifo = 'g_npu.u_npu_endpoint/shared_reads/clients[4].response_cdc/u_fifo'
    if physical_payload:
        payload = c.read(EVIDENCE / 'POINTER_QUERY.json')
        current_adf = OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_pnr.adf')
        if payload['input_adf_sha256'] != c.sha(current_adf):
            raise RuntimeError('physical pointer query belongs to another ADF')
        # Inactive clients 2/3/4 retain pointer control but have no payload RAM.
        # Never add an exception for an absent payload or for stage2.
        log = rc.rtl_text(OUT / 'physical_pointer_query/query.log')
        pins = sorted(set(re.findall(r'\bt:([^\s]+)', log)))
        groups = []
        for client in [2, 3]:
            prefix = 'g_npu.u_npu_endpoint/shared_reads/clients[' + str(client) + '].response_cdc/u_fifo/'
            for stem, first in [('wr', 'wr_gray_rd_sync1'), ('rd', 'rd_gray_wr_sync1')]:
                sources = [p for p in pins if p.startswith((prefix + stem + '_gray[', prefix + stem + '_bin[')) and p.endswith('/CLK')]
                sinks = [p for p in pins if p.startswith(prefix + first + '[') and p.endswith('/D')]
                if not sources or not sinks:
                    raise RuntimeError('missing mapped inactive pointer boundary: ' + prefix + stem)
                for command in ['set_max_delay -datapath_only 4.0', 'set_max_skew 4.0', 'set_false_path -hold']:
                    selected.append(command + ' -from [get_pins {' + ' '.join(sources) +
                        '}] -to [get_pins {' + ' '.join(sinks) + '}]')
                groups.append(dict(client=client, direction=stem, sources=sources, sinks=sinks))
        cells = re.findall(r'\bi:([^\s]+)', rc.rtl_text(OUT / 'physical_payload_query/query.log'))
        if any('/clients[' + str(k) + '].' in p for k in [2, 3, 4] for p in cells):
            raise RuntimeError('unexpected inactive payload exists')
        c.write(EVIDENCE / 'INACTIVE_CLIENT_BOUNDARIES.json', dict(groups=groups,
            payloads_absent=[2, 3, 4], rtl_source=str(PARENT / 'source/vision_soc_endpoint.sv'),
            rtl_sha256=c.sha(PARENT / 'source/vision_soc_endpoint.sv'),
            basis='unused_reader ties s_cmd and s_ready to0 for2..4. Physical query finds no RAM/rd_data; retained pointers remain bounded4ns.'))
    else:
        selected += [
            'set repair_ram [get_cells {' + fifo + '/mem*}]',
            'set repair_sink [get_cells {' + fifo + '/rd_data*}]',
            'set_max_delay -datapath_only 8.0 -from $repair_ram -to $repair_sink',
            'set_false_path -hold -from $repair_ram -to $repair_sink']
    extra = OUT / ('constraints/extra_boundaries_physical.fdc' if physical_payload else
                   'constraints/extra_boundaries_routed.fdc')
    d.write(extra, '\n'.join(selected) + '\n')
    if len(video) != 22 or len(diag) != 18:
        raise RuntimeError('new physical video/mailbox endpoint export census changed')
    for label, lines in [('video', video), ('diag', diag)]:
        for line in lines:
            if line.startswith('set_false_path'):
                if '-hold' not in line or '-setup' in line:
                    raise RuntimeError('changed hold-only CDC contract')
            elif not re.search(r'\{8\}', line):
                raise RuntimeError('changed8ns owned-data/handshake bound')
        d.write(OUT / ('constraints/' + label + '_boundary_routed.fdc'), '\n'.join(lines) + '\n')
    boundaries = [PARENT / 'constraints' / v for v in ['cdc_boundaries.fdc', 'irq_boundary.fdc',
        'rearm_boundary.fdc']] + [OUT / ('constraints/' + v + '_boundary_routed.fdc') for v in ['diag', 'video']] + [extra]
    script = folder / 'report.tcl'
    d.write(script, entry +
        ''.join('source {' + p.as_posix() + '}\n' for p in boundaries) +
        'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\n'
        'puts "REPAIR_ACTUAL_STA_COMPLETE"\nexit\n')
    row['status'] = 'RUNNING_STA'
    save(row)
    step = c.step(folder, 'report', [c.PDS, '-file', script], 420)
    log = rc.rtl_text(folder / 'report.log')
    start = log.find('Executing : source ' + boundaries[0].as_posix())
    errors = [v for v in log[start:].splitlines() if v.startswith(('E:', 'C:'))
              and 'STA-3009: The clock clk_25M is not connected' not in v]
    if start < 0 or step['exit_code'] or errors or 'REPAIR_ACTUAL_STA_COMPLETE' not in log:
        row['status'] = 'FAIL_STA_ENTRY'
        row['stages']['sta'] = dict(step, errors=errors, report_dir=str(folder))
        save(row)
        raise RuntimeError('explicit repair STA constraints or report failed: ' + str(errors))
    for p in boundaries:
        if 'Executing : source ' + p.as_posix() + ' successfully.' not in log:
            raise RuntimeError('constraint source incomplete: ' + str(p))
    import timing
    timing.extract(OUT, 'route_optimize', EVIDENCE / 'TIMING.json')
    result = c.read(EVIDENCE / 'TIMING.json')
    for path, digest in protected.items():
        if c.sha(path) != digest:
            raise RuntimeError('read-only report changed physical input')
    row['stages']['sta'] = dict(step, boundaries=[dict(path=str(p), sha256=c.sha(p)) for p in boundaries],
        export=exported, report_dir=str(folder),
        startup_diagnostics=[v for v in log[:start].splitlines() if v.startswith(('E:', 'C:'))])
    row['status'] = 'PASS_REPORTED_STA_PENDING_COVERAGE' if not any(result['failing_clock_pairs'].values()) else 'ROUTE_PASS_STA_FAIL'
    row['resources'] = c.read(OUT / 'REPAIR.json')['resources']
    save(row)
    # This is the same mapped inverter/netlist, but new routed endpoint reports.
    shutil.copy2(PARENT / 'MANIFEST.json', OUT / 'MANIFEST.json')
    shutil.copy2(PARENT_EVIDENCE / 'PHASE_MAPPING.json', EVIDENCE / 'PHASE_MAPPING.json')
    b.h.OUT, b.h.EVIDENCE = OUT, EVIDENCE
    b.h.configure()
    b.h.hdmi_coverage()
    check()
    print(row['status'], flush=True)


def coverage():
    check()
    import timing
    from pin_repair import audit_reported_constraints
    result = c.read(EVIDENCE / 'TIMING.json')
    root = Path(result['database_root'])
    clients = tuple('g_npu.u_npu_endpoint/shared_reads/clients[' + str(k) + '].response_cdc/u_fifo' for k in [2, 3, 4])
    base = audit_reported_constraints(root, extra_skew_ns=(8.0, 8.0), extra_pointer_only=clients)
    c.write(EVIDENCE / 'FIFO_COVERAGE.json', base)
    checks = {}
    for corner in ['slow', 'fast']:
        rows = timing.tables(root / ('exception_report_' + corner + '_set_max_delay_setup.db'))[0]['rows']
        overrun = [v for v in rows if '/u_gmii_packet_cdc/overrun_sync[0]/' in v['End Point']]
        if len(overrun) != 1 or '/storage_overrun/' not in overrun[0]['Start Point']:
            raise RuntimeError('actual sticky-status first-stage coverage missing')
        for bank in ['rx_bank', 'parser_bank', 'ui_bank', 'pixel_bank']:
            request = [v for v in rows if '/u_video_diag/' in '/' + v['Start Point']
                       and bank + '/request_sync[0]/' in v['End Point']]
            ack = [v for v in rows if bank + '/ack/' in v['Start Point'] and '/ack_meta[' in v['End Point']]
            if not request or not ack:
                raise RuntimeError('diagnostic mailbox coverage missing: ' + bank)
        held = [v for v in rows if '/held[' in v['Start Point'] and '/control_cdc/u_rrsp/' in v['End Point']]
        if not held:
            raise RuntimeError('actual held-bank to MMIO response RAM coverage missing')
        checks[corner] = dict(overrun=overrun, held_paths=len(held),
            worst_max_delay_slack_ns=min(float(v['Slack']) for v in rows))
    extra = rc.rtl_text(OUT / 'constraints/extra_boundaries_physical.fdc')
    reset = [line for line in extra.splitlines() if line.startswith('set_false_path -to ')]
    if len(reset) != 1:
        raise RuntimeError('reset exemption must be one exact clear-pin set')
    pins = re.findall(r'\{([^}]+)\}', reset[0])[-1].split()
    if len(pins) != 18 or any(not p.startswith('u_video_diag/') or not p.endswith('/RS') for p in pins):
        raise RuntimeError('reset exemption escaped the18 diagnostic reset synchronizer clear pins')
    # report() already collected the new HDMI paths; require every check here too.
    hdmi = c.read(EVIDENCE / 'HDMI_ENDPOINT_COVERAGE.json')
    if any(v['distinct_endpoints'] != 27 or v['failing_endpoints'] for v in hdmi['checks'].values()):
        raise RuntimeError('HDMI actual endpoint coverage failed')
    report_log = rc.rtl_text(Path(c.read(OUT / 'RESULT.json')['stages']['sta']['report_dir']) / 'report.log')
    if re.search(r'Executing\s*:\s*(compile|synthesize|place|route)\s', report_log):
        raise RuntimeError('STA unexpectedly ran physical stages')
    c.write(EVIDENCE / 'ADDITIONAL_COVERAGE.json', dict(status='PASS_EXACT_CDC_RESET_AND_MAILBOX_COVERAGE',
        checks=checks, reset_sync_clear_pins=pins, stage2_and_functional_paths='Remain normally timed'))
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != 'PASS_REPORTED_STA_PENDING_COVERAGE':
        raise RuntimeError('real functional timing still failing; no qualification')
    row['status'] = 'PASS_REPORTED_STA_AND_COVERAGE_PENDING_AUDIT'
    save(row)
    print(row['status'], flush=True)


def audit():
    manifest = check()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] not in ['PASS_REPORTED_STA_AND_COVERAGE_PENDING_AUDIT',
                             'READY_FOR_AUTHORIZED_BOARD_DIAGNOSIS']:
        raise RuntimeError('new diagnostic image does not have qualified timing and coverage')
    timing = c.read(EVIDENCE / 'TIMING.json')
    if any(timing['failing_clock_pairs'].values()):
        raise RuntimeError('actual timing failure')
    for path, digest in timing['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('new timing evidence changed')
    part = ET.parse(PROJECT).find('.//part').attrib
    if part != dict(family='Logos2', device='PG2L200H', speedgrade='-6', package='FBB676'):
        raise RuntimeError('target part changed')
    def pins(path):
        values = [v.split('|') for v in rc.rtl_text(path).splitlines()]
        return {v[4]: dict(pad=v[0], bank=v[2], constrained=v[6]) for v in values if len(v) == 7 and v[4]}
    prt = OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_prr_route_optimize.prt')
    expected = b.SOURCE / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_prr_route_optimize.prt')
    if len(pins(prt)) != 153 or pins(prt) != pins(expected):
        raise RuntimeError('actual153pad/bank IO identity changed')
    def diagnostics(folder):
        return [re.sub(r'\[[^\]]+\.fdc', '[FDC', v)
                for v in rc.rtl_text(folder / 'prj_tasks/pnr_1/device_map/run.log').splitlines()
                if v.startswith('C: DeviceMap-')]
    diag = diagnostics(OUT)
    if len(diag) != 13 or diag != diagnostics(b.SOURCE):
        raise RuntimeError('unreviewed Map diagnostic')
    boot = c.read(PARENT_EVIDENCE / 'BOOT_INIT.json')
    if not boot['used_word_plane_match'] or c.sha(boot['netlist']) != boot['netlist_sha256']:
        raise RuntimeError('reused same-synthesis Boot INIT evidence changed')
    if c.sha(manifest['synthesis_input']['path']) != manifest['synthesis_input']['sha256']:
        raise RuntimeError('Router no longer uses the qualified synthesized design')
    result = dict(status='PASS_LIMITED_DIAGNOSTIC_OFFLINE_NOT_BOARD_OR_INDEPENDENT_DRC',
        adf=dict(path=str(OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_pnr.adf')),
                 sha256=c.sha(OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_pnr.adf'))),
        part=part, cpu_hz=125000000, npu_hz=50000000, enable_npu=1, resources=row['resources'],
        pins=dict(path=str(prt), sha256=c.sha(prt), count=153),
        reused_synthesis=manifest['synthesis_input'], rtl_changes_from_validated_diagnostic='NONE',
        boot_evidence_sha256=c.sha(PARENT_EVIDENCE / 'BOOT_INIT.json'),
        route=row['stages']['recovery_route'], timing_sha256=c.sha(EVIDENCE / 'TIMING.json'),
        hdmi_sha256=c.sha(EVIDENCE / 'HDMI_ENDPOINT_COVERAGE.json'),
        cdc_sha256=c.sha(EVIDENCE / 'ADDITIONAL_COVERAGE.json'),
        inherited_map_diagnostics=diag, independent_drc='NOT_PROVEN_NO_VERIFIED_STANDALONE_COMMAND',
        external_io='Receive-only diagnostic; inherited board contract, TX held idle. Not full PCB/externalIO signoff.',
        original_diagnostic_output_incident_sha256=c.sha(OUT / 'OUTPUT_PATH_INCIDENT.json'))
    c.write(EVIDENCE / 'OFFLINE_AUDIT.json', result)
    print('REPAIR_LIMITED_OFFLINE_AUDIT_PASS', flush=True)
    return result


def delivery(action):
    b.OUT, b.EVIDENCE = OUT, EVIDENCE
    b.configure()
    if action == 'bitstream':
        b.bitstream(auditor=audit)
    elif action == 'package':
        b.package(auditor=audit)
        package = c.read(EVIDENCE / 'BOARD_PACKAGE.json')
        bitstream = c.read(EVIDENCE / 'BITSTREAM.json')
        row = c.read(OUT / 'RESULT.json')
        row.update(status='READY_FOR_AUTHORIZED_BOARD_DIAGNOSIS', bitstream=bitstream,
                   board='NOT_RUN_NEW_CONFIGURATION_AUTHORIZATION_REQUIRED',
                   package=package, audit_sha256=c.sha(EVIDENCE / 'OFFLINE_AUDIT.json'))
        save(row)
    else:
        b.board_firmware()


def collect_delivery():
    check()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != 'READY_FOR_AUTHORIZED_BOARD_DIAGNOSIS':
        raise RuntimeError('delivery is not qualified')
    folder = OUT / 'offline_delivery_checks'
    folder.mkdir(exist_ok=False)
    tests = c.step(folder, 'runner_tests', ['py', '-3', '-X', 'utf8', '-m', 'unittest',
        'discover', '-s', d.HERE, '-p', 'test_video_diag_board.py', '-v'], 30)
    if tests['exit_code']:
        raise RuntimeError('runner tests failed')
    shutil.copy2(folder / 'runner_tests.log', EVIDENCE / 'RUNNER_TESTS.log')
    c.write(EVIDENCE / 'RUNNER_TESTS.json', tests)
    timing = c.read(EVIDENCE / 'TIMING.json')
    baseline = c.read(b.SOURCE / 'RESULT.json')
    closure = dict(status='READY_FOR_AUTHORIZED_BOARD_DIAGNOSIS_NOT_VIDEO_PASS',
        resources=row['resources'], resource_delta={k: v - baseline['resources'][k] for k, v in row['resources'].items()},
        placement=row['placement'], frozen_placement=baseline['placement'],
        route=row['stages']['recovery_route']['route_counts'], final_unrouted_overused=[0, 0],
        same_domain_timing={key: [v for v in values if v['Launch Clock'] == v['Capture Clock']]
                            for key, values in timing['summaries'].items()},
        bitstream=row['bitstream']['bitstreams'][0], adf_sha256=row['bitstream']['input_adf_sha256'],
        package=row['package'], firmware_bytes=(OUT / 'board_package/video_diag.bin').stat().st_size,
        board='NOT_RUN_NO_NEW_CONFIGURATION_AUTHORIZATION', physical_gain_claim=False,
        independent_drc='NOT_PROVEN', full_external_io_signoff='NOT_PROVEN',
        original_failure='Board buffer0 first5760 pixels correct; extended1280x10 did not reproduce. Root cause not measured.',
        original_diagnostic_failure='First diagnostic Route PASS but functional Setup FAIL; retained separately.',
        incident_sha256=c.sha(EVIDENCE / 'OUTPUT_PATH_INCIDENT.json'),
        raw_inputs_and_reports=[dict(path=str(p), sha256=c.sha(p)) for p in [
            OUT / 'explicit_sta_physical_payload/report.log', OUT / 'physical_pointer_query/query.log',
            OUT / 'physical_payload_query/query.log', OUT / 'bitgen_r1/generate.log']],
        next='Request single volatile configuration; hold real lock, one720p frame, snapshots, stopped-input coldDDR scan, then visibleHDMI.')
    c.write(EVIDENCE / 'DELIVERY.json', closure)
    print('DELIVERY_ARCHIVED_NOT_BOARD_PASS', flush=True)


def prepare():
    b.configure()
    b.h.rc2.no_other_heavy()
    rc.check_locked()
    parent = c.read(PARENT / 'RESULT.json')
    if parent['status'] != 'ROUTE_PASS_STA_FAIL':
        raise RuntimeError('requires the diagnosed Route PASS / STA FAIL')
    OUT.mkdir(exist_ok=False)
    EVIDENCE.mkdir(exist_ok=False)
    protected = {v['path']: v['sha256'] for v in parent['artifacts']}
    protected[str(PARENT / 'capacity_soc.pds')] = c.sha(PARENT / 'capacity_soc.pds')
    protected.update(c.read(PARENT_EVIDENCE / 'TIMING.json')['source_sha256'])
    protected[str(PARENT / 'RESULT.json')] = c.sha(PARENT / 'RESULT.json')
    protected[str(PARENT / 'MANIFEST.json')] = c.sha(PARENT / 'MANIFEST.json')
    from scf_generate import primitives
    leaf = primitives(Path(parent['vm']['path']))

    def regs(prefix, stem):
        found = [p[:-6] if p.endswith('_vname') else p for p, kind in leaf
                 if kind.startswith('GTP_DFF') and p.startswith(prefix + '/')
                 and '/' not in p[len(prefix) + 1:]
                 and re.match(re.escape(stem) + r'(?:\[|_vname$|$)', p.rsplit('/', 1)[1])]
        if not found:
            raise RuntimeError('missing actual synchronizer: ' + prefix + '/' + stem)
        return found

    lines, groups = [], []

    def add(label, sources, sinks, bound, skew=False, ram=False):
        if not sources or not sinks:
            raise RuntimeError('empty CDC boundary: ' + label)
        start = '[get_cells {' + ' '.join(sources) + '}]'
        end = ('[get_cells {' + ' '.join(sinks) + '}]' if ram else
               '[get_pins {' + ' '.join(v + '/D' for v in sinks) + '}]')
        lines.extend(['set_max_delay -datapath_only ' + str(bound) + ' -from ' + start + ' -to ' + end,
                      'set_false_path -hold -from ' + start + ' -to ' + end])
        if skew:
            lines.append('set_max_skew ' + str(bound) + ' -from ' + start + ' -to ' + end)
        groups.append(dict(boundary=label, sources=sources, destinations=sinks,
                           bound_ns=bound, skew=skew))

    rg = 'u_ethernet_video_link/u_gmii_packet_cdc'
    add('sticky_storage_overrun_first_stage', regs(rg, 'storage_overrun'),
        [v for v in regs(rg, 'overrun_sync') if v.endswith('[0]')], 3.6)
    fifo = 'g_npu.u_npu_endpoint/shared_reads/clients[4].response_cdc/u_fifo'
    for stem, first in [('wr', 'wr_gray_rd_sync1'), ('rd', 'rd_gray_wr_sync1')]:
        add(fifo + '/' + stem, regs(fifo, stem + '_gray') + regs(fifo, stem + '_bin'),
            regs(fifo, first), 4.0, skew=True)
    ram = [p for p, kind in leaf if p.startswith(fifo + '/mem')
           and kind.startswith(('GTP_RAM', 'GTP_DRM'))]
    add(fifo + '/payload', ram, regs(fifo, 'rd_data'), 8.0)
    reset = []
    for stem in ['rr', 'pr', 'ur', 'xr', 'nr']:
        reset += regs('u_video_diag', stem)
    for bank in ['rx_bank', 'parser_bank', 'ui_bank', 'pixel_bank']:
        reset += regs('u_video_diag/' + bank, 'reset_sync')
    if len(reset) != 18:
        raise RuntimeError('reset synchronizer census changed')
    # Only asynchronous clear pins of the reset synchronizers are exempted.
    # Their D paths and downstream locally released resets remain timed.
    lines.append('set_false_path -to [get_pins {' + ' '.join(v + '/C' for v in reset) + '}]')
    folder = OUT / 'constraints'
    folder.mkdir()
    scf = folder / 'exact_synth_repair.scf'
    d.write(scf, rc.rtl_text(PARENT / 'constraints/exact_synth.scf') +
            '\n# Missing, RTL-proven first-stage CDC and reset synchronizer clear pins only.\n' +
            '\n'.join(lines) + '\n')
    d.write(folder / 'extra_boundaries.fdc', '\n'.join(lines) + '\n')
    tree = ET.parse(PARENT / 'capacity_soc.pds')
    for member in tree.getroot().findall('members'):
        if member.get('category') not in ['design_set', 'cons_set', 'pnr_cons_set']:
            continue
        for item in member.iter('item'):
            if 'file' not in item.attrib:
                continue
            path = Path(item.get('file'))
            path = path if path.is_absolute() else PARENT / path
            if path.suffix == '.pcf':
                target = OUT / 'constraints' / path.name
                shutil.copy2(path, target)
                protected[str(path)] = c.sha(path)
                path = target
            item.set('file', scf.as_posix() if path.name == 'exact_synth.scf' else path.as_posix())
    for option in tree.iter('option'):
        if option.get('name') == 'include_path':
            for item in option.iter('item'):
                path = Path(item.get('value'))
                item.set('value', (path if path.is_absolute() else PARENT / path).as_posix())
    tree.write(PROJECT, encoding='utf-8', xml_declaration=True)
    placed = PARENT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_plc.adf')
    source_evidence = {
        name: dict(path=str(PARENT / 'source' / name), sha256=c.sha(PARENT / 'source' / name))
        for name in ['gmii_packet_slot_cdc.sv', 'async_fifo_gray.sv', 'vision_video_diag.sv']}
    record = dict(status='PREPARED_TIMING_REPAIR_NOT_QUALIFIED', protected=protected,
        synthesis_input=parent['adf'], placement=dict(path=str(placed), sha256=c.sha(placed)),
        resources=parent['resources'], source_evidence=source_evidence, cdc_groups=groups,
        reset_sync_cells=reset, constraints=dict(path=str(scf), sha256=c.sha(scf),
        count=c.read(PARENT_EVIDENCE / 'MAP_CONSTRAINTS.json')['constraint_count'] + len(lines)),
        rtl_delta='NONE', seed=5, decongestion=1,
        hypothesis='CPU8.511ns path is84percent route delay; NPU20.324ns path is60percent route. '
                   'Reuse identical placement; performance Router with documented slack_weight80. '
                   'CDC corrections never exempt same-domain CPU/NPU/RX/DDR paths.',
        limits=dict(map_seconds=360, route_seconds=1860, hold_seconds=960, sta_seconds=420,
                    no_progress_minutes=10, trials=1),
        stop_rule='No second repair trial or seed change. Tool errors or timeout stop; '
                  'all functional Setup/Hold/Recovery/Removal, Gray bounds and HDMI27x4 must pass.',
        manual=dict(path='A:/pango/PDS_2025.2-ads/doc/UG990004_Tcl_Command_User_Guide.pdf',
                    pages='109-111', route_mode='performance', slack_weight=80))
    c.write(OUT / 'REPAIR.json', record)
    c.write(EVIDENCE / 'REPAIR.json', record)
    save(dict(status='PREPARED', stages={}, bitstream='NOT_GENERATED', board='NOT_RUN'))
    check()
    print('PREPARED_SAME_PLACEMENT_TIMING_REPAIR', len(lines), len(reset), flush=True)


def physical(stage):
    b.h.rc2.no_other_heavy()
    m = check()
    row = c.read(OUT / 'RESULT.json')
    expected = {'map': 'PREPARED', 'route': 'PASS_MAP', 'supported_route': 'FAIL_ROUTE',
                'recovery_place': 'FAIL_SUPPORTED_ROUTE', 'entry_place': 'FAIL_RECOVERY_PLACE',
                'recovery_route': 'PASS_ENTRY_PLACE',
                'hold': 'PASS_RECOVERY_ROUTE'}[stage]
    if row['status'] != expected or stage in row['stages']:
        raise RuntimeError('single bounded repair stage only')
    script = 'open_project {' + PROJECT.as_posix() + '}\nset_option max_threads 16\n'
    mapped = OUT / ('prj_tasks/pnr_1/device_map/' + c.TOP + '_map.adf')
    routed = OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_route.adf')
    if stage == 'map':
        script += ('dev_map -force_to_run -input_db_file {' + Path(m['synthesis_input']['path']).as_posix() + '}\n')
        budget = 360
    elif stage in ['recovery_place', 'entry_place']:
        if not (OUT / 'OUTPUT_PATH_INCIDENT.json').exists():
            raise RuntimeError('not the documented lost-PLC recovery')
        if stage == 'entry_place':
            log = rc.rtl_text(OUT / 'recovery_place.log')
            if 'CommandPub-0012' not in log or 'Process "Place" started.' in log:
                raise RuntimeError('not the disabled Place entry caused by external Route input')
            script += ('set_option -options {input_db_file {} input_place_db_file {}} '
                       '[get_actions route -of_objects [get_tasks pnr_1]]\n')
        script += ('set_option -options {strategy 0} [get_tasks pnr_1]\n'
            'set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} '
            '[get_actions pnr -of_objects [get_tasks pnr_1]]\n'
            'set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 '
            'dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true '
            'optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]\n'
            'place -force_to_run -input_db_file {' + mapped.as_posix() + '}\n')
        budget = 960
    elif stage in ['route', 'supported_route', 'recovery_route']:
        if stage == 'recovery_route':
            if 'placement' not in row:
                import sys
                sys.path.insert(0, str(d.REPO / 'tools'))
                from summarize_c10_placement import parse
                summary = parse(OUT / 'prj_tasks/pnr_1/place_route/place.cgs')
                row['placement'] = dict(worst_percent=summary['worst_windows'][0]['congestion_percent'],
                    over100=summary['windows_over_100_percent'],
                    over200=len(summary['windows_over_200_percent']),
                    wirelength=summary['placement_metrics']['final_ep_fp']['wire_length_raw'])
            def bindings(path):
                values = [v.split('|') for v in rc.rtl_text(path).splitlines()]
                return {v[4]: (v[0], v[2], v[6]) for v in values if len(v) == 7 and v[4]}
            old = bindings(b.SOURCE / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_prr_route_optimize.prt'))
            new = bindings(OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_prr_place.prt'))
            if len(new) != 153 or new != old or any(v[2] != 'YES' for v in new.values()):
                raise RuntimeError('new recovery layout153pad/bank/constraint identity failed')
            free = int(b.subprocess.check_output(['powershell', '-NoProfile', '-Command',
                '(Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory'], text=True).strip())
            if free < 8 * 1024 * 1024:
                raise RuntimeError('less than8GiB free; Router not launched')
            row['route_precheck'] = dict(pads=153, same_frozen_bindings=True, free_memory_kib=free,
                plc_sha256=c.sha(OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_plc.adf')),
                placement=row['placement'], logic_resources=m['resources'])
        if stage == 'supported_route':
            original = rc.rtl_text(OUT / 'route.log')
            if "Value 'performance' is not legal" not in original or 'Executing : route ' in original:
                raise RuntimeError('not the unsupported-option rejection before Router launch')
        placement = (dict(path=str(OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_plc.adf')))
                     if stage == 'recovery_route' else row.get('placement_input', m['placement']))
        mode = 'performance' if stage == 'route' else 'normal'
        script += ('set_option -options {route_mode ' + mode + ' slack_weight 80 optimize_routing_recovery true} '
                   '[get_actions route -of_objects [get_tasks pnr_1]]\n'
                   'route -force_to_run -input_db_file {' + mapped.as_posix() +
                   '} -input_place_db_file {' + Path(placement['path']).as_posix() + '}\n')
        budget = 1860
    else:
        script += ('route_optimize -force_to_run -input_db_file {' + routed.as_posix() +
                   '} -fix_hold_violation_in_route TRUE '
                   '-fix_hold_violation_threshold_for_clock_path_cross_srb 100 '
                   '-fix_hold_violation_threshold_for_clk_tree 50\n')
        budget = 960
    script += 'save_project\nputs "DIAG_SAME_PLACE_REPAIR_COMPLETE"\nexit\n'
    path = OUT / (stage + '.tcl')
    d.write(path, script)
    if stage in ['recovery_route', 'hold']:
        row['pre_' + stage + '_milestones'] = snapshot_artifacts('before_' + stage)
    row['status'] = 'RUNNING_' + stage.upper()
    save(row)
    step = c.step(OUT, stage, [c.PDS, '-file', path], budget)
    log = rc.rtl_text(OUT / (stage + '.log'))
    invalid = re.search(r'(?m)^E:|Executing\s*:\s*(compile|synthesize)' +
                        (r'\s' if stage in ['recovery_place', 'entry_place'] else r'|Executing\s*:\s*place\s'), log)
    valid = not step['exit_code'] and not invalid and 'DIAG_SAME_PLACE_REPAIR_COMPLETE' in log
    extra = {}
    if stage == 'map':
        report = OUT / 'prj_tasks/pnr_1/device_map/constraint_check.ccr'
        expected = 'Found 0 error(s), 0 critical warning(s), 0 warning(s), out of %d constraint(s)' % m['constraints']['count']
        valid = valid and report.exists() and expected in rc.rtl_text(report)
        extra.update(expected_constraint_check=expected, constraint_check_sha256=c.sha(report) if report.exists() else None)
    if stage in ['route', 'supported_route', 'recovery_route'] and (OUT / 'prj_tasks/pnr_1/place_route/run_route.log').exists():
        report = OUT / 'prj_tasks/pnr_1/place_route/run_route.log'
        text = rc.rtl_text(report)
        counts = re.findall(r'Total net:\s*(\d+),\s*route succeed net:\s*(\d+)', text)
        unroute = re.findall(r'Unrouted general nets.*?:\s*(\d+)\(overused:\s*(\d+)\)', text)
        valid = valid and counts and counts[-1][0] == counts[-1][1] and unroute[-1] == ('0', '0')
        extra.update(route_counts=counts[-1] if counts else None, final_unrouted_overused=unroute[-1] if unroute else None)
    if stage == 'entry_place' and valid:
        import sys
        sys.path.insert(0, str(d.REPO / 'tools'))
        from summarize_c10_placement import parse
        summary = parse(OUT / 'prj_tasks/pnr_1/place_route/place.cgs')
        row['placement'] = dict(worst_percent=summary['worst_windows'][0]['congestion_percent'],
            over100=summary['windows_over_100_percent'], over200=len(summary['windows_over_200_percent']),
            wirelength=summary['placement_metrics']['final_ep_fp']['wire_length_raw'])
        row['resources'] = m['resources']
    row['stages'][stage] = dict(step, script_sha256=c.sha(path), **extra)
    row['status'] = ('PASS_' if valid else 'FAIL_') + stage.upper()
    row['artifacts'] = [dict(path=str(p), sha256=c.sha(p), bytes=p.stat().st_size)
        for p in (OUT / 'prj_tasks/pnr_1').rglob('*') if p.is_file()
        and p.suffix in ['.adf', '.prt', '.dmr', '.ror']]
    save(row)
    check()
    if not valid:
        raise RuntimeError('first repair stage failure; no blind retry')
    print(row['status'], step['seconds'], flush=True)


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('action', choices=['prepare', 'recover_output_paths', 'collect_preflight', 'query', 'layout_export',
        'map', 'route', 'supported_route', 'recovery_place', 'entry_place', 'recovery_route', 'hold', 'report', 'coverage',
        'audit', 'bitstream', 'board_firmware', 'package', 'report_with_compile', 'report_local_entry',
        'resume_local_report', 'query_payload', 'query_remainders', 'report_physical_payload', 'collect_delivery'])
    args = p.parse_args()
    if args.action == 'prepare':
        prepare()
    elif args.action == 'recover_output_paths':
        recover_output_paths()
    elif args.action == 'collect_preflight':
        collect_preflight()
    elif args.action == 'query':
        query()
    elif args.action == 'layout_export':
        layout_export()
    elif args.action == 'report':
        report()
    elif args.action == 'report_with_compile':
        report(repair_entry=True)
    elif args.action == 'report_local_entry':
        report(repair_entry=True, local_entry=True)
    elif args.action == 'resume_local_report':
        report(repair_entry=True, local_entry=True, resume_export=True)
    elif args.action == 'query_payload':
        query_payload()
    elif args.action == 'query_remainders':
        query_remainders()
    elif args.action == 'report_physical_payload':
        report(local_entry=True, physical_payload=True)
    elif args.action == 'coverage':
        coverage()
    elif args.action == 'audit':
        audit()
    elif args.action in ['bitstream', 'board_firmware', 'package']:
        delivery(args.action)
    elif args.action == 'collect_delivery':
        collect_delivery()
    else:
        physical(args.action)
