"""Audit the single finished Route, then read its actual slow/fast timing DB."""
import argparse
import importlib.util
from pathlib import Path
import re
import shutil
import xml.etree.ElementTree as ET

spec = importlib.util.spec_from_file_location('route', Path(__file__).with_name('route.py'))
r = importlib.util.module_from_spec(spec)
spec.loader.exec_module(r)
n, s, OUT = r.n, r.s, r.OUT


def audit():
    record = n.read(OUT / 'RESULT.json')
    if record['status'].startswith(('RUNNING', 'PREPARED')):
        raise RuntimeError('Route still active or not run')
    for p, digest in record['protected_source_files'].items():
        if n.sha(Path(p)) != digest:
            raise RuntimeError('protected physical input changed')
    log = OUT / 'prj_tasks/pnr_1/place_route/run_route.log'
    text = log.read_text(errors='replace')
    final = re.findall(r'Unrouted nets at iteration (\d+).*?:\s*(\d+)\s*$', text, re.M)
    project = r.states(OUT / 'capacity_soc.pds')
    database = OUT / ('prj_tasks/pnr_1/place_route/' + s.TOP + '_route.adf')
    valid = (project.get('Route') == 'OK' and record['exit_code'] == 0 and database.exists() and
        "Design '" + s.TOP + "' has been routed successfully." in text and final and int(final[-1][1]) == 0 and
        not re.search(r'(?m)^E:', text) and not record['unexpected_synth_or_place'] and not record.get('stop_requested_at'))
    if valid and record['status'] == 'FAIL_ROUTE_OR_TOOL_SEE_LOG':
        # The launched runner used an incorrect _rte suffix. Preserve its result;
        # only actual tool states, success marker, final zero and DB qualify Route.
        archived = OUT / 'RESULT_runner_original.json'
        if archived.exists():
            raise RuntimeError('reporter correction already applied')
        shutil.copy2(OUT / 'RESULT.json', archived)
        record['reporter_correction'] = {'original_status': record['status'], 'original_result_sha256': n.sha(archived),
            'reason': 'Executed runner expected _rte.adf; PDS2025.2 actually emits _route.adf. No tool rerun or RTL change.',
            'executed_runner': str(OUT / 'executed_route_runner.py'),
            'executed_runner_sha256': n.sha(OUT / 'executed_route_runner.py')}
        record['status'] = 'PASS_ROUTE_ONLY_MULTICORNER_STA_PENDING'
        record['routed_database'] = {'path': str(database), 'sha256': n.sha(database), 'bytes': database.stat().st_size}
        r.persist(record)
    if not valid:
        raise RuntimeError('actual Route not qualified; preserve diagnostic without STA launch')
    result = {'status': 'PASS_ACTUAL_PDS_ROUTE_NOT_STA_BITSTREAM_BOARD', 'project_states': project,
        'unrouted_final': int(final[-1][1]), 'last_detail_iteration': int(final[-1][0]),
        'explicit_success_marker': True, 'route_log': {'path': str(log), 'sha256': n.sha(log)},
        'database': {'path': str(database), 'sha256': n.sha(database), 'bytes': database.stat().st_size},
        'result_sha256': n.sha(OUT / 'RESULT.json'), 'route_seconds': record['elapsed_seconds'],
        'source_physical_hashes_unchanged': True,
        'overlap_counts_reported': list(map(int, re.findall(r'Number of Nodes with overlaps.*?:\s*(\d+)', text))),
        'limits': 'Route stage and connectivity only; multi-corner timing/CDC/IO/DRC review and new CPU execution remain required.'}
    n.write(n.EVIDENCE / 'ROUTE_AUDIT.json', result)
    return result


def timing():
    actual = audit()
    out = OUT / 'routed_timing_review'
    out.mkdir(exist_ok=False)
    project = OUT / 'capacity_soc.pds'
    protected = {str(p): n.sha(p) for p in [project, Path(actual['database']['path'])]}
    script = out / 'report.tcl'
    script.write_text('open_project {' + project.as_posix() + '}\nset_option max_threads 8\n'
        'open_design -action route\n'
        'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\n'
        'puts "NATIVE_ROUTED_TIMING_READONLY_COMPLETE_NO_FLOW_NO_SAVE"\nexit\n')
    run = n.step(out, 'report', [n.base.PDS, '-file', script], 420)
    log = (out / 'report.log').read_text(errors='replace')
    if 'NATIVE_ROUTED_TIMING_READONLY_COMPLETE_NO_FLOW_NO_SAVE' not in log:
        raise RuntimeError('routed timing export incomplete')
    if any(n.sha(Path(p)) != digest for p, digest in protected.items()):
        raise RuntimeError('read-only routed database changed')
    extract(run, protected)


def extract(run=None, protected=None):
    actual = audit()
    out = OUT / 'routed_timing_review'
    if run is None:
        run = n.read(out / 'report.json')
    if protected is None:
        protected = {actual['database']['path']: actual['database']['sha256']}
    if any(n.sha(Path(p)) != digest for p, digest in protected.items()):
        raise RuntimeError('read-only routed input changed')
    log = (out / 'report.log').read_text(errors='replace')
    if 'NATIVE_ROUTED_TIMING_READONLY_COMPLETE_NO_FLOW_NO_SAVE' not in log:
        raise RuntimeError('no finished read-only report')
    folders = list((OUT / 'design_workspace').rglob('report_timing_slow_setup.db'))
    if len(folders) != 1 or '/route/' not in folders[0].as_posix():
        raise RuntimeError('not the exact routed timing report')
    root = folders[0].parent
    tables, paths, sources = {}, {}, {}
    for corner in ['slow', 'fast']:
        for check in ['setup', 'hold', 'recovery', 'removal']:
            key = corner + '/' + check
            for is_path in [False, True]:
                p = root / ('report_timing_' + corner + ('_path_' if is_path else '_') + check + '.db')
                table = ET.parse(p).getroot().find('table')
                heads = [x.text or '' for x in table.findall('./column_headers/data')]
                rows = [dict(zip(heads, [x.text or '' for x in row.findall('data')])) for row in table.findall('row')]
                sources[str(p)] = {'sha256': n.sha(p), 'bytes': p.stat().st_size}
                if not is_path:
                    tables[key] = rows
                else:
                    selected = {}
                    for row in rows:
                        clocks = row['Launch Clock'] + '/' + row['Capture Clock']
                        if clocks not in selected or float(row['Slack']) < float(selected[clocks]['Slack']):
                            selected[clocks] = row
                    paths[key] = selected
    failing = {key: [row for row in rows if int(row['Failing Endpoints'])] for key, rows in tables.items()}
    unconstrained = sorted(set(re.findall(r"Port '([^']+)' is not constrained", log)))
    metadata = {}
    for name in ['check_timing_summary.db', 'report_timing_clock_summary.db', 'report_clock_interaction.db',
                 'report_timing_settings.db', 'report_timing_slow_mpw.db', 'report_timing_fast_mpw.db']:
        p = root / name
        sources[str(p)] = {'sha256': n.sha(p), 'bytes': p.stat().st_size}
        metadata[name] = []
        for table in ET.parse(p).getroot().iter('table'):
            heads = [x.text or '' for x in table.findall('./column_headers/data')]
            metadata[name].append({'title': table.get('title'),
                'rows': [dict(zip(heads, [x.text or '' for x in row.findall('data')])) for row in table.findall('row')]})
    result = {'status': 'FAIL_ROUTED_TIMING_OR_IO_NOT_SIGNED_OFF' if any(failing.values()) or unconstrained else 'INCOMPLETE_CDC_IO_DRC_SIGNOFF_REVIEW_REQUIRED',
        'scope': 'ACTUAL_ROUTED_SLOW_FAST_TIMING_NOT_BITSTREAM_OR_BOARD', 'summaries': tables,
        'failing_clock_pairs': failing, 'worst_reported_paths': paths, 'unconstrained_ports_reported': unconstrained,
        'sources': sources, 'clock_io_mpw_metadata': metadata, 'route_audit_sha256': n.sha(n.EVIDENCE / 'ROUTE_AUDIT.json'),
        'routed_adf_sha256': actual['database']['sha256'], 'report_log_sha256': n.sha(out / 'report.log'),
        'export_step': run, 'protected_readonly_hashes': protected,
        'limits': 'Worst 100 paths per group are diagnostic, not exhaustive CDC validation. No exceptions or clocks changed. Async endpoints and IO must be classified structurally before any constraint edit.'}
    result['blocking_path_review'] = [
        {'family': 'RGMII_PACKET_POINTER_TO_SYNC1', 'observed': 'wptr/rptr -> gray_rsync1/gray_wsync1',
         'rtl_fact': 'gmii_packet_slot_cdc has registered Gray pointers, two-stage synchronizers and EOF/release slot ownership',
         'required': 'Verify mapped sync1 collections, Gray skew/data-only bounds and stage2 timing; do not time unrelated clock phase or blanket-exempt Ethernet'},
        {'family': 'NPU_IRQ_META', 'observed': 'shared_reads/clients[5].response_cdc/payload_q[147] -> irq_meta',
         'rtl_fact': 'endpoint IRQ is a two-stage sink, but n_irq combines visibility/protocol_error including s_error derived from payload/epoch checks',
         'required': 'Prove or register a stable/sticky source IRQ in NPU domain, then audit the exact first-stage boundary; two sink FFs alone do not prove glitch-free source'},
        {'family': 'AXI_ASYNC_FIFO_DATA', 'observed': 'u_ddr_axi_cdc/u_w and u_r RAM -> rd_data',
         'rtl_fact': 'FIFO memory write is in wr_clk; read register and pointer are in rd_clk, guarded by synchronized nonempty ownership',
         'required': 'Prove write-to-read ownership/stability and bound the actual crossing; preserve ordinary rd_bin-to-rd_data same-domain timing explicitly protected by strict.fdc'},
        {'family': 'DDR_PHY_SERDES_HOLD', 'observed': 'phy_wrdata/phy_addr source -> IO TX_DATA or TS_CTRL',
         'rtl_fact': 'Real DDR PHY paths currently carry MultiCycle Path Setup -end 2; these are not generic asynchronous FIFO pointers',
         'required': 'Audit vendor phase/IOCKDIV/serializer and setup+hold edge contract; repair real hold or a proven constraint defect, never blanket false-path DDR'}]
    n.write(n.EVIDENCE / 'ROUTED_TIMING.json', result)
    print(result['status'], flush=True)
    for key, rows in failing.items():
        if rows:
            print(key, rows, flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['audit', 'timing', 'extract'])
    args = parser.parse_args()
    {'audit': audit, 'timing': timing, 'extract': extract}[args.action]()
