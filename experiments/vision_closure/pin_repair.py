"""Restore four proven RGMII TX pad bindings on the qualified IRQ netlist."""
import argparse
from collections import Counter
import re
import shutil
import subprocess
import sys
from pathlib import Path

import implementation as imp
import run as c


OUT = c.OUT / 'pin_repair_r2'
PROJECT = OUT / 'capacity_soc.pds'


def save(row):
    c.write(OUT / 'RESULT.json', row)
    c.write(c.EVIDENCE / 'PIN_REPAIR.json', row)


def main(stage, collect_only=False):
    imp.gate()
    imp.no_other_heavy()
    if subprocess.check_output(['powershell', '-NoProfile', '-Command',
            "Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'wsl.exe' -and $_.CommandLine -match '/tmp/c10-.*obj/sim' } | Select-Object -ExpandProperty ProcessId"], text=True).strip():
        raise RuntimeError('CPU simulation still active')
    old = c.read(c.EVIDENCE / 'IMPLEMENTATION.json')
    if stage == 'synth':
        OUT.mkdir(exist_ok=False)
        failure = c.read(c.OUT / 'pin_repair_r1/RESULT.json')
        if failure['status'] != 'FAIL_DEV_MAP':
            raise RuntimeError('preserve first SCF binding failure')
        c.write(c.EVIDENCE / 'PIN_REPAIR_SCF_FAILURE.json', failure)
        audit = c.read(c.EVIDENCE / 'POSTROUTE_AUDIT.json')
        if len(audit['unbound_ports']) != 4 or len(audit['board_pin_mismatches']) != 4:
            raise RuntimeError('repair requires exactly the evidenced four missing TX pads')
        board = Path(audit['board_binding_provenance']['path'])
        if c.sha(board) != audit['board_binding_provenance']['sha256']:
            raise RuntimeError('board binding source changed')
        reference = c.REPO / 'designs/v0.2.0-r0-ethernet-camera-720p/project/colorbar2hdmi_ddr_test.fdc'
        expected = audit['board_binding_provenance']['expected_tx_pads']
        second = dict(re.findall(r'define_attribute \{p:(phy0_txd\[\d\])\} \{PAP_IO_LOC\} \{([^}]+)\}', reference.read_text(encoding='utf-8-sig')))
        if expected != second:
            raise RuntimeError('independent historical board bindings disagree')
        tx = [line for line in board.read_text(encoding='utf-8-sig').splitlines()
              if re.match(r'define_attribute \{p:phy0_txd\[\d\]\}', line)]
        if len(tx) != 28:
            raise RuntimeError('expected four times seven IO attributes')
        pin = OUT / 'board_with_tx_pins.fdc'
        base = next(Path(v['path']) for v in old['inputs'] if v['path'].endswith('/main150_npu_d_strict.fdc'))
        pin.write_text(base.read_text(encoding='utf-8-sig') + '\n# Restore independently corroborated board TX pads.\n' + '\n'.join(tx) + '\n')
        script = (imp.OUT / 'synth.tcl').read_text()
        script = re.sub(r'create_project \{[^}]+\}', 'create_project {' + PROJECT.as_posix() + '}', script, count=1)
        if script.count(base.as_posix()) != 1:
            raise RuntimeError('single board FDC anchor')
        script = script.replace(base.as_posix(), pin.as_posix())
        script = script.rsplit('exit', 1)[0] + 'puts "CLOSURE_PIN_REPAIR_COMPLETE"\nexit\n'
        roms = []
        for source in old['rom_inputs']:
            target = OUT / source['relative_path']
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source['path'], target)
            if c.sha(target) != source['sha256']:
                raise RuntimeError('ROM snapshot changed')
            roms.append(dict(source, path=str(target)))
        protected = {v['path']: v['sha256'] for v in old['inputs'] + old['rom_inputs']}
        protected.update({old['adf']['path']: old['adf']['sha256'],
                          str(board): c.sha(board), str(reference): c.sha(reference),
                          str(pin): c.sha(pin)})
        row = {'status': 'RUNNING_SYNTH', 'source_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=c.REPO, text=True).strip(),
               'resources': old['resources'], 'protected_inputs': protected, 'expected_tx_pads': expected,
               'stages': {}, 'rom_inputs': roms, 'baseline_resources': old['resources'],
               'change': 'FDC IO metadata only: restore four historical TX pads and FAST slew; same IRQ RTL/Boot/PLL/clocks, own new synthesis and physical databases',
               'constraint_limit': 'No invented PHY delay/output delay; external TX timing still blocks bitstream.',
               'seed': 5, 'decongestion': 1, 'synthesis_repeated': 'NECESSARY_FDC_COMPILE_ENTRY_AFTER_PROVEN_SCF_REJECTION', 'rearm_included': False}
    else:
        row = c.read(OUT / 'RESULT.json')
        previous = {'dev_map': 'PASS_SYNTH_INIT', 'place': 'PASS_DEV_MAP', 'route': 'PASS_PLACE',
                    'route_optimize': 'PASS_ROUTE'}[stage]
        if row['status'] != ('RUNNING_' + stage.upper() if collect_only else previous) or stage in row['stages']:
            raise RuntimeError('single stage prerequisite/repetition gate')
        script = 'open_project {' + PROJECT.as_posix() + '}\nset_option max_threads 16\n'
        script += '''set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal optimize_routing_recovery true} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 100 fix_hold_violation_threshold_for_clk_tree 50} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
'''
        if stage == 'dev_map':
            exact = next(Path(p) for p in c.read(c.EVIDENCE / 'MATCHED_ROUTE.json')['protected_inputs']
                         if p.endswith('closure_synth_alias.scf'))
            script += 'add_constraint {' + exact.as_posix() + '}\n'
            row['protected_inputs'][str(exact)] = c.sha(exact)
        minutes = {'dev_map': 5, 'place': 15, 'route': 15, 'route_optimize': 10}[stage]
        script += ('launch_tasks [get_tasks pnr_1] -to_action ' + stage + '\n'
            'set code [catch {wait_on_tasks [get_tasks pnr_1] -to_action ' + stage + ' -timeout ' + str(minutes) + '} message]\n'
            'puts "CLOSURE_PIN_WAIT code=$code message=$message"\n'
            'if {$code} {catch {stop_flow -all}; save_project; exit 2}\n'
            'save_project\nputs "CLOSURE_PIN_REPAIR_COMPLETE"\nexit\n')
    for path, digest in row['protected_inputs'].items():
        if c.sha(path) != digest:
            raise RuntimeError('qualified input changed ' + path)
    path = OUT / (stage + '.tcl')
    if collect_only:
        if stage != 'place' or path.read_text() != script:
            raise RuntimeError('only re-collect the unchanged completed Place')
        row['collector_recovery'] = 'Initial KeyError final_ep_fp: PDS prints padded positive TNS/WNS. Whitespace parser corrected; completed Place log and ADF reused, no EDA rerun.'
    else:
        path.write_text(script)
    row['status'] = 'RUNNING_' + stage.upper()
    save(row)
    budget = {'synth': 1900, 'dev_map': 360, 'place': 960, 'route': 960, 'route_optimize': 660}[stage]
    result = c.read(OUT / (stage + '.json')) if collect_only else c.step(OUT, stage, [c.PDS, '-file', path], budget)
    log = (OUT / (stage + '.log')).read_text(errors='replace')
    unexpected = stage != 'synth' and bool(re.search(r'Executing\s*:\s*(compile|synthesize)', log))
    valid = result['exit_code'] == 0 and 'CLOSURE_PIN_REPAIR_COMPLETE' in log and not re.search(r'(?m)^E:', log) and not unexpected
    title = {'synth': 'Synthesize', 'dev_map': 'Device Map', 'place': 'Place', 'route': 'Route', 'route_optimize': 'Route Optimize'}[stage]
    valid = valid and imp.states(PROJECT).get(title) == 'OK'
    row['stages'][stage] = dict(result, unexpected_compile_or_synthesis=unexpected,
                                project_state=imp.states(PROJECT).get(title), script_sha256=c.sha(path))
    row['status'] = ('PASS_' if valid else 'FAIL_') + stage.upper()
    if valid and stage == 'dev_map':
        check = OUT / 'prj_tasks/pnr_1/device_map/constraint_check.ccr'
        row['map_constraint_check'] = {'path': str(check), 'sha256': c.sha(check)}
        if 'Found 0 error(s), 0 critical warning(s), 0 warning(s), out of 96 constraint(s)' not in check.read_text():
            row['status'] = 'FAIL_MAP_CONSTRAINT_AUDIT'
            valid = False
    if valid and stage == 'place':
        from summarize_c10_placement import parse
        summary = parse(OUT / 'prj_tasks/pnr_1/place_route/place.cgs')
        row['placement'] = {'worst_percent': summary['worst_windows'][0]['congestion_percent'],
            'over100': summary['windows_over_100_percent'],
            'over200': len(summary['windows_over_200_percent']),
            'wirelength': summary['placement_metrics']['final_ep_fp']['wire_length_raw']}
        pins = OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_prr_place.prt')
        binding = [v.split('|') for v in pins.read_text().splitlines()]
        binding = [v for v in binding if len(v) == 7 and v[4]]
        row['pin_bindings'] = {v[4]: {'pad': v[0], 'constrained': v[6]} for v in binding}
        expected = row['expected_tx_pads']
        if any(v[6] != 'YES' or (v[4] in expected and v[0] != expected[v[4]]) for v in binding):
            row['status'] = 'FAIL_PLACE_PIN_AUDIT'
            valid = False
    if stage == 'synth' and valid:
        import importlib.util
        spec = importlib.util.spec_from_file_location('native_pin_resources', c.REPO / 'experiments/vision_native/run.py')
        native = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(native)
        row['resources'] = native.resource_values(log)
        row['deltas'] = {k: v - old['resources'][k] for k, v in row['resources'].items()}
        for extension in ['vm', 'adf', 'snr']:
            p = OUT / ('prj_tasks/syn_1/synthesize/' + c.TOP + ('' if extension == 'snr' else '_syn') + '.' + extension)
            row[extension] = {'path': str(p), 'sha256': c.sha(p), 'bytes': p.stat().st_size}
        save(row)
        image = next(v['path'] for v in row['rom_inputs'] if v['relative_path'].endswith('boot_image.memh'))
        check = c.step(OUT, 'boot_audit', ['py', '-3', '-X', 'utf8', c.REPO / 'tools/audit_c10_boot_init.py',
            '--netlist', row['vm']['path'], '--image', image, '--check-lanes', '--out', c.EVIDENCE / 'PIN_REPAIR_BOOT_INIT.json'], 120)
        if check['exit_code']:
            raise RuntimeError('new synthesis Boot INIT audit failed')
        row['status'] = 'PASS_SYNTH_INIT'
        row['boot_audit_sha256'] = c.sha(c.EVIDENCE / 'PIN_REPAIR_BOOT_INIT.json')
    row['artifacts'] = [{'path': str(p), 'sha256': c.sha(p), 'bytes': p.stat().st_size}
                        for p in (OUT / 'prj_tasks/pnr_1').rglob('*')
                        if p.suffix in ['.adf', '.prt', '.plr', '.cgs', '.dmr', '.ror']]
    for source, digest in row['protected_inputs'].items():
        if c.sha(source) != digest:
            raise RuntimeError('stage mutated protected input')
    save(row)
    c.verify()
    print(row['status'], result['seconds'], flush=True)
    if not valid:
        raise RuntimeError('stop at first physical stage failure')


def audit_reported_constraints(root, extra_skew_ns=(), extra_native=(), extra_pointer_only=()):
    import timing
    payloads = {'u_ddr_axi_cdc/u_' + channel + '/u_fifo'
                for channel in ['aw', 'w', 'b', 'ar', 'r']}
    native = {'g_npu.u_npu_endpoint/' + name + '/u_fifo' for name in [
        'control_cdc/u_wreq', 'control_cdc/u_wrsp', 'control_cdc/u_rreq',
        'control_cdc/u_rrsp', 'shared_reads/command_cdc', 'writer/packets',
        'writer/acknowledgments', 'shared_reads/clients[0].response_cdc',
        'shared_reads/clients[1].response_cdc', 'shared_reads/clients[5].response_cdc']}
    native.update(extra_native)
    payloads.update(native - {'g_npu.u_npu_endpoint/control_cdc/u_wrsp/u_fifo'})
    pointers = {fifo + '/' + name for fifo in
                ({'u_ddr_axi_cdc/u_' + ch + '/u_fifo' for ch in ['aw', 'w', 'b', 'ar', 'r']} | native | set(extra_pointer_only))
                for name in ['wr_gray_rd_sync1', 'rd_gray_wr_sync1']}
    pointers.update({'u_ethernet_video_link/u_gmii_packet_cdc/' + name
                     for name in ['wptr_gray_rsync1', 'rptr_gray_wsync1']})
    checks, hashes = {}, {}
    for corner in ['slow', 'fast']:
        p = root / ('exception_report_' + corner + '_set_max_delay_setup.db')
        rows = timing.tables(p)[0]['rows']
        hashes[str(p)] = c.sha(p)
        actual_payloads = Counter(r['End Point'].split('/rd_data[')[0]
                                  for r in rows if '/rd_data[' in r['End Point'])
        actual_pointers = Counter(r['End Point'].split('sync1[')[0] + 'sync1'
                                  for r in rows if 'sync1[' in r['End Point'])
        irq = [r for r in rows if '/irq_meta/' in r['End Point']]
        if set(actual_payloads) != payloads or set(actual_pointers) != pointers or len(irq) != 1:
            raise RuntimeError('missing/unexpected actual FIFO, Gray or IRQ exception coverage')
        if any(float(r['Slack']) < 0 for r in rows):
            raise RuntimeError('actual maximum-delay violation')
        extra = {}
        for name in ['mpw', 'skew', 'path_max_skew']:
            p = root / ('report_timing_' + corner + '_' + name + '.db')
            hashes[str(p)] = c.sha(p)
            summary = timing.tables(p)[0]
            bad = [r for r in summary['rows'] if
                   int(r.get('Failing Endpoints', r.get('Failing End Point', '0'))) or
                   ('Slack' in r and float(r['Slack']) < 0)]
            if bad or not summary['rows']:
                raise RuntimeError('missing/failing actual ' + corner + '/' + name)
            if name == 'path_max_skew':
                if len(summary['rows']) != len(pointers) + len(extra_skew_ns):
                    raise RuntimeError('Gray/explicit additional skew coverage changed')
                if extra_skew_ns:
                    extra_bounds = Counter(float(v) for v in extra_skew_ns)
                    actual_bounds = Counter(float(r['Required Skew']) for r in summary['rows'])
                    if any(actual_bounds[v] != count for v, count in extra_bounds.items()):
                        raise RuntimeError('explicit additional skew bounds missing')
            extra[name] = summary
        checks[corner] = {'payload_fifo_paths': dict(actual_payloads),
                          'gray_first_stage_paths': dict(actual_pointers),
                          'irq': irq, 'extra_checks': extra}
    return {'status': 'PASS_ACTUAL_REPORT_COVERAGE_NOT_IO_SIGNOFF',
            'checks': checks, 'source_sha256': hashes,
            'limits': 'PDS endpoint paths are capped at 100 per pair. Counts are reported path coverage, not a census of all constrained RAM bits. Raw reports retained.'}


def sta(collect_only=False):
    imp.no_other_heavy()
    c.verify()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != 'PASS_ROUTE_OPTIMIZE':
        raise RuntimeError('optimized physical design required')
    folder = OUT / 'explicit_sta'
    if not collect_only:
        folder.mkdir(exist_ok=False)
    adf = OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_pnr.adf')
    protected = {str(adf): c.sha(adf), str(PROJECT): c.sha(PROJECT)}
    script = folder / 'report.tcl'
    content = ('open_project {' + PROJECT.as_posix() + '}\nopen_design -action route_optimize\n' +
        ''.join('source {' + (c.REPO / 'experiments/vision_closure' / name).as_posix() + '}\n'
                for name in ['cdc_boundaries.fdc', 'irq_boundary.fdc']) +
        'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\n'
        'puts "CLOSURE_PIN_STA_COMPLETE"\nexit\n')
    if collect_only:
        if script.read_text() != content:
            raise RuntimeError('completed STA script changed')
        result = c.read(folder / 'report.json')
        if c.sha(folder / 'report.log') != result['log_sha256']:
            raise RuntimeError('completed STA log changed')
    else:
        script.write_text(content)
        result = c.step(folder, 'report', [c.PDS, '-file', script], 300)
    log = (folder / 'report.log').read_text(errors='replace')
    errors = [v for v in log.splitlines() if v.startswith(('E:', 'C:')) and 'STA-3009: The clock clk_25M is not connected' not in v]
    source_start = log.index('Executing : source ' +
                             (c.REPO / 'experiments/vision_closure/cdc_boundaries.fdc').as_posix())
    startup_diagnostics = [v for v in log[:source_start].splitlines() if v in errors]
    corrected_errors = [v for v in log[source_start:].splitlines() if v in errors]
    expected_lines = {12, 13, 32, 33, 48, 49, 64, 65, 72, 73, 80, 81, 88, 89}
    actual_lines = set()
    for diagnostic in startup_diagnostics:
        match = re.search(r'^C: SDC-2039: \[.+/closure_synth_alias.scf\(line number: (\d+)\)\]', diagnostic)
        if not match:
            raise RuntimeError('unknown startup constraint diagnostic')
        actual_lines.add(int(match.group(1)))
    for name in ['cdc_boundaries.fdc', 'irq_boundary.fdc']:
        if 'Executing : source ' + (c.REPO / 'experiments/vision_closure' / name).as_posix() + ' successfully.' not in log:
            raise RuntimeError('corrective source did not complete')
    if result['exit_code'] or corrected_errors or actual_lines != expected_lines or len(startup_diagnostics) != 14 or 'CLOSURE_PIN_STA_COMPLETE' not in log:
        raise RuntimeError('new physical STA report failed ' + repr(errors))
    if errors and not collect_only:
        raise RuntimeError('preserve first strict collection failure; inspect stale aliases before read-only collection')
    import timing
    timing.extract(OUT, 'route_optimize', c.EVIDENCE / 'PIN_REPAIR_TIMING.json')
    timing_result = c.read(c.EVIDENCE / 'PIN_REPAIR_TIMING.json')
    coverage = audit_reported_constraints(Path(timing_result['database_root']))
    c.write(c.EVIDENCE / 'PIN_REPAIR_CONSTRAINT_COVERAGE.json', coverage)
    stored_adf = next(v for v in row['artifacts'] if v['path'] == str(adf))
    if c.sha(adf) != stored_adf['sha256']:
        raise RuntimeError('STA mutated optimized ADF')
    for path, digest in protected.items():
        if c.sha(path) != digest:
            raise RuntimeError('STA mutated physical input')
    row['timing'] = {'step': result, 'evidence': str(c.EVIDENCE / 'PIN_REPAIR_TIMING.json'),
                     'sha256': c.sha(c.EVIDENCE / 'PIN_REPAIR_TIMING.json'), 'protected_unchanged': protected,
                     'explicit_constraints': True, 'io_signoff': 'PENDING_EXTERNAL_CONTRACTS',
                     'startup_alias_diagnostics': startup_diagnostics,
                     'initial_strict_collection': 'REJECTED_14_STALE_SYNTH_ALIAS_STARTPOINTS',
                     'collection_recovery': 'NO_STA_RERUN. Same completed report explicitly sources mapped CDC/IRQ primitives after open_design; all 14 payload FIFOs, 32 Gray boundaries and IRQ verified in Slow/Fast exception and skew reports. Stale startup diagnostics remain visible; default GUI timing is not signed off.',
                     'coverage_evidence': str(c.EVIDENCE / 'PIN_REPAIR_CONSTRAINT_COVERAGE.json'),
                     'coverage_sha256': c.sha(c.EVIDENCE / 'PIN_REPAIR_CONSTRAINT_COVERAGE.json')}
    row['status'] = 'PASS_NEW_ROUTE_REPORTED_TIMING_IO_PENDING' if not any(timing_result['failing_clock_pairs'].values()) else 'ROUTE_PASS_STA_FAIL'
    save(row)
    print(row['status'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['synth', 'dev_map', 'place', 'route', 'route_optimize', 'sta'])
    parser.add_argument('--collect-only', action='store_true')
    args = parser.parse_args()
    sta(args.collect_only) if args.stage == 'sta' else main(args.stage, args.collect_only)
