"""One isolated physical candidate, using the qualified Seed5/decon1 flow."""
import argparse
import importlib.util
import json
from pathlib import Path
import re
import sys
from types import SimpleNamespace

import run as c
PDS = c.PDS.with_name('pds_shell.exe')


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, file)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def constraints(folder):
    sys.path.insert(0, str(c.REPO / 'experiments/vision_closure'))
    from scf_generate import primitives
    netlist = folder / ('prj_tasks/syn_1/synthesize/' + c.TOP + '_syn.vm')
    # VM escapes scalar/net collisions with _vname; the ADF keeps original names.
    leaf = [(re.sub(r'_vname(?=/|$)', '', name), kind)
            for name, kind in primitives(netlist)]
    actual = dict(leaf)
    parent = c.REPAIR / 'soc_parallel_agu_r3/constraints/exact_synth.scf'
    lines = []
    for line in parent.read_text('utf-8').splitlines():
        if 'u_video_lease/' in line or 'u_detection_osd/' in line:
            continue
        # The native CDC RAMs can merge primitive lanes differently after mapping.
        def ram_alias(match):
            names = match.group(1).split()
            if names and all('/mem' in name for name in names):
                prefix = names[0].split('/mem')[0]
                names = [p for p, kind in leaf if p.startswith(prefix + '/mem') and
                         kind.startswith(('GTP_RAM', 'GTP_DRM'))]
            return '[get_cells {' + ' '.join(names) + '}]'
        line = re.sub(r'\[get_cells \{([^}]+)\}\]', ram_alias, line)
        for kind, names in re.findall(r'\[get_(cells|pins) \{([^}]+)\}\]', line):
            missing = [name for name in names.split() if
                       (name.rsplit('/', 1)[0] if kind == 'pins' else name) not in actual]
            if missing:
                raise RuntimeError('Changed inherited constraint endpoint: ' + missing[0])
        lines.append(line)

    groups = []
    def regs(prefix, stem):
        return [p for p, kind in leaf if p.startswith(prefix + '/') and
                '/' not in p[len(prefix) + 1:] and kind.startswith('GTP_DFF') and
                re.match(re.escape(stem) + r'(?:\[|_vname$|$)', p.rsplit('/', 1)[1])]

    def add(name, sources, sinks, bound=8.0, skew=False):
        if not sinks or sources == []:
            raise RuntimeError('Missing new CDC boundary: ' + name)
        a = '' if sources is None else ' -from [get_cells {' + ' '.join(sources) + '}]'
        if all(actual[p].startswith('GTP_DFF') for p in sinks):
            b = ' -to [get_pins {' + ' '.join(p + '/D' for p in sinks) + '}]'
        else:
            b = ' -to [get_cells {' + ' '.join(sinks) + '}]'
        lines.append('set_max_delay -datapath_only ' + str(bound) + a + b)
        if skew:
            lines.append('set_max_skew ' + str(bound) + a + b)
        lines.append('set_false_path -hold' + a + b)
        groups.append(dict(name=name, sources=sources, sinks=sinks, bound_ns=bound, skew=skew))

    owner = 'u_async_banks'
    for source, sink in [('request_n', 'request_u[0]'), ('release_n', 'release_u[0]'),
                         ('write_offer', 'write_offer_w[0]'), ('offer_ui', 'offer_n[0]'),
                         ('fault_ui', 'fault_n[0]')]:
        add(owner + '/' + sink, regs(owner, source), regs(owner, sink))
    # The parser's held packet0 level enters exactly this first synchronizer flop.
    add(owner + '/pending', None, regs(owner, 'pending_u[0]'))
    offer = sum((regs(owner, stem) for stem in ['offer_bank', 'offer_id', 'offer_stamp', 'offer_network']), [])
    destination = sum((regs(owner, stem) for stem in ['frame_base', 'frame_id', 'frame_stamp', 'frame_network_id']), [])
    add(owner + '/held_descriptor', offer, destination, 8.0, True)
    add(owner + '/network_id', regs('u_ethernet_video_link/u_pc_video_udp_rx', 'active_frame_id'),
        regs(owner, 'latest_network'), 8.0, True)
    osd = 'u_detection_osd'
    for source, sink in [('request', 'request_p[0]'), ('ack_p', 'ack_n[0]')]:
        add(osd + '/' + sink, regs(osd, source), regs(osd, sink))
    add(osd + '/time_gray', regs(owner, 'time_gray'), regs(osd, 'time_meta'), 8.0, True)
    stage = sum((regs(osd, stem) for stem in ['stage', 'stage_id', 'stage_count', 'stage_stamp']), [])
    active = sum((regs(osd, stem) for stem in ['active_boxes', 'displayed_frame_id', 'active_count', 'active_stamp']), [])
    add(osd + '/held_boxes', stage, active, 8.0, True)
    # ACK telemetry stays stable until the next request; CPU reads only after ACK.
    add(osd + '/held_ack_telemetry', sum((regs(osd, stem) for stem in
        ['ack_time', 'ack_video_sequence', 'ack_scans', 'ack_updates']), []),
        [p for p, kind in leaf if p.startswith('g_npu.u_npu_endpoint/control_cdc/u_rrsp/u_fifo/mem')
         and kind.startswith(('GTP_RAM', 'GTP_DRM'))], 8.0, True)
    path = folder / 'async.scf'
    path.write_text('\n'.join(lines) + '\n', 'utf-8')
    c.save(folder / 'CDC.json', dict(status='BOUND_SYNTH_ENDPOINTS_NOT_STA', groups=groups,
                                   netlist_sha256=c.sha(netlist), scf_sha256=c.sha(path)))
    return path


def physical(folder, stage, entry_attempt=1):
    script = 'open_project {' + (folder / 'async_soc.pds').as_posix() + '}\nset_option max_threads 16\n'
    if stage == 'dev_map':
        scf = folder / 'async.scf'
        if not scf.exists():
            scf = constraints(folder)
        vm = folder / ('prj_tasks/syn_1/synthesize/' + c.TOP + '_syn.vm')
        if not (folder / 'BOOT_INIT.json').exists():
            c.step(folder, 'boot', [sys.executable, c.REPO / 'tools/audit_c10_boot_init.py',
               '--netlist', vm, '--image', folder / 'snapshot/source/soc/boot_image.memh',
               '--check-lanes', '--out', folder / 'BOOT_INIT.json'], 120)
        script += 'add_constraint {' + scf.as_posix() + '}\n'
    script += '''set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal slack_weight 99 optimize_routing_recovery true} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 0 fix_hold_violation_threshold_for_clk_tree 0} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
'''
    minutes = dict(dev_map=5, place=15, route=30, route_optimize=15)[stage]
    if stage == 'dev_map':
        adf = folder / ('prj_tasks/syn_1/synthesize/' + c.TOP + '_syn.adf')
        command = 'dev_map -force_to_run -input_db_file {' + adf.as_posix() + '}'
    elif stage == 'route':
        prefix = folder / 'prj_tasks/pnr_1'
        command = ('route -force_to_run -input_db_file {' + (prefix / 'device_map' / (c.TOP + '_map.adf')).as_posix() +
                   '} -input_place_db_file {' + (prefix / 'place_route' / (c.TOP + '_plc.adf')).as_posix() + '}')
    elif stage == 'route_optimize':
        command = 'route_optimize -force_to_run -input_db_file {' + (folder / 'prj_tasks/pnr_1/place_route' / (c.TOP + '_route.adf')).as_posix() + '}'
    else:
        command = ('launch_tasks [get_tasks pnr_1] -to_action ' + stage + '\n' +
                   'wait_on_tasks [get_tasks pnr_1] -to_action ' + stage + ' -timeout ' + str(minutes))
    script += 'if {[catch {' + command + '} message]} {puts $message;catch {stop_flow -all};save_project;exit 2}\nsave_project\nexit\n'
    label = stage + ('_entry%d' % entry_attempt if entry_attempt > 1 else '')
    path = folder / (label + '.tcl')
    if path.exists():
        raise RuntimeError('Stage already attempted; preserve its first result: ' + stage)
    path.write_text(script, 'utf-8')
    c.step(folder, label, [PDS, '-file', path], minutes * 60 + 60)
    errors = re.findall(r'(?m)^E:.*', (folder / (label + '.stdout')).read_text(errors='replace'))
    if errors:
        raise RuntimeError(errors[0])
    if stage == 'dev_map':
        report = (folder / 'prj_tasks/pnr_1/device_map/constraint_check.ccr').read_text(errors='replace')
        print('\n'.join(line for line in report.splitlines() if 'Found ' in line), flush=True)
        if re.search(r'Found [1-9]', report):
            raise RuntimeError('Device Map constraint failure; original report retained')
    if stage == 'route':
        log = (folder / 'prj_tasks/pnr_1/place_route/run_route.log').read_text(errors='replace')
        nets = re.findall(r'Total net:\s*(\d+),\s*route succeed net:\s*(\d+)', log)
        if not nets or nets[-1][0] != nets[-1][1]:
            raise RuntimeError('Incomplete route; original report retained')


def sta(folder, entry_attempt=1):
    entry = 'open_project {' + (folder / 'async_soc.pds').as_posix() + '}\n'
    # Same routed export fix as the qualified npu_target_soc_repair runner.
    entry += ''.join('set_option -options {input_db_file {}} [get_actions ' + stage +
        ' -of_objects [get_tasks pnr_1]]\n' for stage in ['dev_map', 'place', 'route_optimize'])
    entry += 'set_option -options {input_db_file {} input_place_db_file {}} [get_actions route -of_objects [get_tasks pnr_1]]\n'
    entry += 'open_design -action route_optimize\n'
    suffix = '_entry%d' % entry_attempt if entry_attempt > 1 else ''
    export_label, sta_label = 'export' + suffix, 'sta' + suffix
    export = folder / 'effective.fdc'
    path = folder / (export_label + '.tcl')
    path.write_text(entry + 'export_timing_constraint -file {' + export.as_posix() + '}\n' +
                    'get_pins {*shared_reads/clients*.response_cdc/u_fifo/*/CLK}\n' +
                    'get_pins {*shared_reads/clients*.response_cdc/u_fifo/*sync1*/D}\nexit\n', 'utf-8')
    c.step(folder, export_label, [PDS, '-file', path], 180)
    selected = []
    for line in export.read_text('utf-8-sig').splitlines():
        command = re.sub(r'\s+', ' ', line.lstrip('#')).strip()
        if command.startswith(('set_max_delay ', 'set_max_skew ', 'set_false_path ')) and any(
            stem in command for stem in ['u_gmii_packet_cdc/overrun_sync',
                'clients[4].response_cdc/u_fifo/', 'u_video_diag/', 'u_async_banks/', 'u_detection_osd/']):
            selected.append(command)
    pins = sorted(set(re.findall(r'\bt:([^\s]+)', (folder / (export_label + '.stdout')).read_text(errors='replace'))))
    for client in [2, 3]:
        prefix = 'g_npu.u_npu_endpoint/shared_reads/clients[%d].response_cdc/u_fifo/' % client
        for stem, first in [('wr', 'wr_gray_rd_sync1'), ('rd', 'rd_gray_wr_sync1')]:
            sources = [p for p in pins if p.startswith((prefix + stem + '_gray[', prefix + stem + '_bin[')) and p.endswith('/CLK')]
            sinks = [p for p in pins if p.startswith(prefix + first + '[') and p.endswith('/D')]
            if not sources or not sinks:
                raise RuntimeError('Missing retained inactive pointer boundary: ' + prefix + stem)
            for command in ['set_max_delay -datapath_only 4.0', 'set_max_skew 4.0', 'set_false_path -hold']:
                selected.append(command + ' -from [get_pins {' + ' '.join(sources) + '}] -to [get_pins {' + ' '.join(sinks) + '}]')
    extra = folder / 'routed_extra.fdc'
    extra.write_text('\n'.join(selected) + '\n', 'utf-8')
    boundaries = [c.BASE / 'rc2_video_diag_r1/constraints' / name for name in
                  ['cdc_boundaries.fdc', 'irq_boundary.fdc', 'rearm_boundary.fdc']] + [extra]
    path = folder / (sta_label + '.tcl')
    path.write_text(entry + ''.join('source {' + p.as_posix() + '}\n' for p in boundaries) +
                    'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\n' +
                    'puts "ASYNC_STA_COMPLETE"\nexit\n', 'utf-8')
    c.step(folder, sta_label, [PDS, '-file', path], 420)
    analyze_sta(folder, entry_attempt)


def analyze_sta(folder, entry_attempt=1):
    sys.path.insert(0, str(c.REPO / 'experiments/vision_closure'))
    sta_label = 'sta' + ('_entry%d' % entry_attempt if entry_attempt > 1 else '')
    log = (folder / (sta_label + '.stdout')).read_text(errors='replace')
    first_boundary = c.BASE / 'rc2_video_diag_r1/constraints/cdc_boundaries.fdc'
    sourced = log[log.index('Executing : source ' + first_boundary.as_posix()):]
    errors = [line for line in sourced.splitlines() if line.startswith(('E:', 'C:')) and
              'STA-3009: The clock clk_25M is not connected' not in line]
    if errors or 'ASYNC_STA_COMPLETE' not in log:
        raise RuntimeError('Routed constraint/report failure: ' + repr(errors[:3]))
    timing = load('async_timing', c.REPO / 'experiments/vision_closure/timing.py')
    timing.c = SimpleNamespace(sha=c.sha, write=c.save)
    if not (folder / 'TIMING.json').exists():
        timing.extract(folder / 'design_workspace', 'route_optimize', folder / 'TIMING.json')
    result = json.loads((folder / 'TIMING.json').read_text('utf-8'))
    if any(result['failing_clock_pairs'].values()):
        raise RuntimeError('Routed STA failure; inspect first original path before changes')
    root = Path(result['database_root'])
    expected = {color + '_out[%d]' % bit for color in 'rgb' for bit in range(8)} | {'de_out', 'hs_out', 'vs_out'}
    hdmi = {}
    for corner in ['slow', 'fast']:
        for check in ['setup', 'hold']:
            rows = [row for table in timing.tables(root / ('report_timing_%s_path_%s.db' % (corner, check)))
                    for row in table['rows'] if row.get('End Point') in expected]
            if len(rows) != 27 or {row['End Point'] for row in rows} != expected or any(
                row['Exception'] or row['Launch Clock'] != 'pix_clk' or row['Capture Clock'] != 'hdmi_pix_pad' or
                abs(float(row['Requirement']) - 6.734) > .002 or float(row['Slack']) < 0 for row in rows):
                raise RuntimeError('HDMI27 timing coverage failure: ' + corner + '/' + check)
            hdmi[corner + '/' + check] = min(float(row['Slack']) for row in rows)
    from pin_repair import audit_reported_constraints
    inactive = tuple('g_npu.u_npu_endpoint/shared_reads/clients[%d].response_cdc/u_fifo' % i for i in [2, 3, 4])
    coverage = audit_reported_constraints(root, extra_skew_ns=(8.0,) * 5, extra_pointer_only=inactive)
    c.save(folder / 'CDC_COVERAGE.json', coverage)
    c.save(folder / 'HDMI.json', hdmi)


def bitstream(folder):
    for name in ['TIMING.json', 'CDC_COVERAGE.json', 'HDMI.json', 'BOOT_INIT.json']:
        if not (folder / name).exists():
            raise RuntimeError('Missing physical qualification: ' + name)
    if json.loads((folder / 'TIMING.json').read_text())['status'].startswith('FAIL'):
        raise RuntimeError('Actual timing failure prevents bitstream generation')
    entry = 'open_project {' + (folder / 'async_soc.pds').as_posix() + '}\n'
    adf = folder / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_pnr.adf')
    adf_digest = c.sha(adf)
    path = folder / 'routed_netlist.tcl'
    path.write_text(entry + 'gen_netlist -of_flow pnr_1 -force_to_run -input_db_file {' + adf.as_posix() +
                    '} -func_sim_only -sdf_annotate FALSE\nexit\n', 'utf-8')
    c.step(folder, 'routed_netlist', [PDS, '-file', path], 300)
    sys.path.insert(0, str(c.REPO / 'experiments/vision_video'))
    audit = load('async_boot_audit', c.REPO / 'experiments/vision_video/npu_target_soc_repair.py')
    audit.OUT = folder
    audit.audit_routed_boot()
    def pins(path):
        result = {}
        for line in path.read_text('utf-8-sig').splitlines():
            fields = line.split('|')
            if len(fields) == 7 and fields[4]:
                result[fields[4]] = (fields[0], fields[2], fields[6])
        return result
    name = c.TOP + '_prr_route_optimize.prt'
    current = pins(folder / 'prj_tasks/pnr_1/place_route' / name)
    parent = pins(c.REPAIR / 'soc_parallel_agu_r3/prj_tasks/pnr_1/place_route' / name)
    if len(current) != 153 or current != parent:
        raise RuntimeError('Pad/bank assignments differ from the protected board baseline')
    path = folder / 'bitstream.tcl'
    path.write_text(entry + 'gen_bit_stream -of_flow pnr_1 -input_db_file {' + adf.as_posix() +
        '} -create_bit_file TRUE -write_drm_data TRUE -disable_cyclic_redundancy_checking FALSE\n'
        'puts "ASYNC_BITGEN_COMPLETE"\nexit\n', 'utf-8')
    c.step(folder, 'bitstream', [PDS, '-file', path], 600)
    log = (folder / 'bitstream.stdout').read_text(errors='replace')
    bits = list((folder / 'prj_tasks/pnr_1/generate_bitstream').glob('*.sbit'))
    if len(bits) != 1 or 'Generating Programming File done.' not in log or \
            'ASYNC_BITGEN_COMPLETE' not in log or c.sha(adf) != adf_digest:
        raise RuntimeError('Incomplete bitstream or changed routed ADF')
    manifest = json.loads((c.OUT / 'MANIFEST.json').read_text('utf-8'))
    manifest['host_sha256'] = {name: c.sha(c.OUT / 'host' / name) for name in
                               ['host.py', 'async_sender.cs', 'async_sender.exe']}
    manifest['firmware_bytes'] = (c.OUT / 'firmware/npu_async.bin').stat().st_size
    manifest['firmware_sha256'] = {p.name: c.sha(p) for p in (c.OUT / 'firmware').iterdir()
                                   if p.suffix in ['.c', '.h', '.S', '.ld', '.elf', '.bin']}
    manifest['physical_candidate'] = dict(status='ROUTED_STA_BOOT_PINS_BITSTREAM_NOT_BOARD',
        folder=str(folder), adf_sha256=adf_digest, bitstream=str(bits[0]),
        rtl_inputs_manifest_sha256=c.sha(folder/'INPUTS.json'),constraints_sha256=c.sha(folder/'async.scf'),
        bitstream_sha256=c.sha(bits[0]), board_access=False, baseline_r13='UNTOUCHED')
    c.save(c.OUT / 'MANIFEST.json', manifest)
    print(json.dumps(manifest['physical_candidate']), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['constraints', 'dev_map', 'place', 'route', 'route_optimize', 'sta', 'analyze-sta', 'bitstream'])
    parser.add_argument('--attempt', type=int, default=3)
    parser.add_argument('--entry', type=int, default=1)
    args = parser.parse_args()
    folder = c.OUT / ('soc_synth_r%d' % args.attempt)
    if args.stage == 'constraints':
        print(constraints(folder))
    elif args.stage == 'sta':
        sta(folder, args.entry)
    elif args.stage == 'analyze-sta':
        analyze_sta(folder, args.entry)
    elif args.stage == 'bitstream':
        bitstream(folder)
    else:
        physical(folder, args.stage, args.entry)
