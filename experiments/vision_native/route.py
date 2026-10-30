"""One bounded Route of the already qualified native placed database, no re-Place."""
import argparse
from datetime import datetime
import importlib.util
import json
from pathlib import Path
import re
import shutil
import subprocess
import time
import xml.etree.ElementTree as ET

spec = importlib.util.spec_from_file_location('soc', Path(__file__).with_name('soc.py'))
s = importlib.util.module_from_spec(spec)
spec.loader.exec_module(s)
n = s.n
from run_c10_boot_placement import states

SOURCE = s.OUT
OUT = n.OUT / 'diagnostic_route_r1'
BUDGET = 2700
SAMPLE = 600


def stamp():
    return datetime.now().astimezone().isoformat()


def gate():
    s.gate()
    syn = n.read(n.EVIDENCE / 'SOC_SYNTHESIS.json')
    place = n.read(n.EVIDENCE / 'PLACEMENT.json')
    comparison = n.read(n.EVIDENCE / 'PLACEMENT_COMPARISON.json')
    boot = n.read(n.EVIDENCE / 'BOOT_INIT_AUDIT.json')
    if syn['status'] != 'PASS_SYNTHESIS_ONLY' or place['status'] != 'PASS_PLACE_ONLY':
        raise RuntimeError('synthesis/Place gate')
    if boot['status'] != 'PASS_STATIC_USED_WORDS_INIT_PLANES_NOT_CONNECTIVITY_OR_BOARD':
        raise RuntimeError('Boot gate')
    if boot['netlist_sha256'] != syn['vm']['sha256'] or not comparison['global_physical_gain']:
        raise RuntimeError('same-source/systemic gain gate')
    for row in syn['inputs'] + syn['rom_inputs']:
        if n.sha(Path(row['path'])) != row['sha256']:
            raise RuntimeError('qualified source changed: ' + row['path'])
    for field in ['vm', 'adf', 'snr']:
        if n.sha(Path(syn[field]['path'])) != syn[field]['sha256']:
            raise RuntimeError('qualified synthesis artifact changed')
    for field in ['adf', 'plr', 'cgs', 'dmr']:
        for artifact in place[field]:
            if n.sha(Path(artifact['path'])) != artifact['sha256']:
                raise RuntimeError('qualified Place artifact changed')
    before = states(SOURCE / 'capacity_soc.pds')
    if any(before.get(k) != 'OK' for k in ['Synthesize', 'Device Map', 'Place']) or before.get('Route') != 'INIT':
        raise RuntimeError('not an untouched qualified Place')
    return syn, comparison


def persist(record):
    n.write(OUT / 'RESULT.json', record)
    n.write(n.EVIDENCE / 'ROUTE.json', record)


def prepare():
    syn, comparison = gate()
    OUT.mkdir(exist_ok=False)
    protected = {str(p): n.sha(p) for p in [SOURCE / 'capacity_soc.pds',
        SOURCE / ('prj_tasks/pnr_1/place_route/' + s.TOP + '_plc.adf'), Path(syn['adf']['path'])]}
    for folder in ['device_map', 'place_route']:
        src = SOURCE / 'prj_tasks/pnr_1' / folder
        for p in [src] + list(src.rglob('*')):
            if p.is_symlink() or getattr(p.stat(), 'st_file_attributes', 0) & 0x400:
                raise RuntimeError('linked physical input: ' + str(p))
        shutil.copytree(src, OUT / 'prj_tasks/pnr_1' / folder, copy_function=shutil.copy2)
    syn_copy = OUT / ('prj_tasks/syn_1/synthesize/' + s.TOP + '_syn.adf')
    syn_copy.parent.mkdir(parents=True)
    shutil.copy2(syn['adf']['path'], syn_copy)
    tree = ET.parse(SOURCE / 'capacity_soc.pds')
    for node in tree.iter():
        for key in ['file', 'name']:
            value = node.get(key, '')
            if not value or not (key == 'file' or node.tag == 'file'):
                continue
            relative = value.replace('\\', '/')
            if not relative.startswith('prj_tasks/pnr_1/') and relative != 'prj_tasks/syn_1/synthesize/' + s.TOP + '_syn.adf':
                node.set(key, (SOURCE / value).resolve().as_posix())
        if node.tag == 'option' and node.get('name') == 'include_path':
            for item in node.findall('./list/item'):
                item.set('value', (SOURCE / item.get('value')).resolve().as_posix())
    tree.write(OUT / 'capacity_soc.pds', encoding='UTF-8', xml_declaration=True)
    if states(OUT / 'capacity_soc.pds') != states(SOURCE / 'capacity_soc.pds'):
        raise RuntimeError('cloned task states changed')
    for path, digest in protected.items():
        relative = Path(path).relative_to(SOURCE)
        if relative.name != 'capacity_soc.pds' and n.sha(OUT / relative) != digest:
            raise RuntimeError('database copy SHA mismatch')
    record = {'status': 'PREPARED_NOT_ROUTED', 'scope': 'ONE_NATIVE_DIAGNOSTIC_ROUTE_NOT_STA_OR_BOARD',
        'prepared_at': stamp(), 'source_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=n.REPO, text=True).strip(),
        'source': str(SOURCE), 'directory': str(OUT), 'resources': syn['resources'],
        'cpu_hz': 125000000, 'npu_hz': 50000000, 'enable_npu': 1,
        'protected_source_files': protected, 'same_seed': 5, 'decongestion': 1,
        'budget_seconds': BUDGET, 'sample_seconds': SAMPLE, 'observations': [],
        'synthesis_allowed': False, 'place_allowed': False,
        'stop_rule': '45min hard budget, unrecoverable Router error, or two consecutive 10min intervals with <1% unrouted AND overuse improvement while >1000 unrouted; snapshot then native stop_flow/verified isolated console interrupt.',
        'decision': 'KEEP_FOR_THIS_SINGLE_BOUNDED_ROUTE_NOT_TIMING_SIGNOFF',
        'rationale': {'worst_percent': [297.4, 256.56], 'over100': [82, 35], 'over200': [21, 6],
            'wire_length': [2499214, 755841], 'macro_sites_apm': [290, 80], 'macro_sites_drm': [396, 244],
            'slow_same_domain_setup_ns_cpu_npu': [[0.591, 1.399], [0.756, 1.052]],
            'risks': ['six windows still >200%', 'NPU slow Setup margin fell 0.347ns',
                'CDC/RGMII/DDR Hold still not signed off; some cross-domain Hold worsened',
                'new firmware built but not executed; simulated latency 32.566571M NPU cycles']},
        'qualification_sha256': {name: n.sha(n.EVIDENCE / name) for name in ['SOC_SYNTHESIS.json',
            'BOOT_INIT_AUDIT.json', 'PLACEMENT.json', 'PLACEMENT_COMPARISON.json', 'PLACED_TIMING.json']}}
    persist(record)
    print('PREPARED_NATIVE_ROUTE_NO_FLOW ' + str(OUT), flush=True)


def sample(elapsed):
    path = OUT / 'prj_tasks/pnr_1/place_route/run_route.log'
    text = path.read_text(errors='replace') if path.exists() else ''
    rows = re.findall(r'Unrouted general nets at iteration (\d+).*?:\s*(\d+)\(overused:\s*(\d+)\)', text)
    row = {'elapsed_seconds': round(elapsed, 2), 'at': stamp(), 'log_bytes': path.stat().st_size if path.exists() else 0,
        'progress': dict(zip(['iteration', 'unrouted', 'overused'], map(int, rows[-1]))) if rows else None,
        'last_relevant_lines': [line for line in text.splitlines() if re.search(r'Unrouted|Stage:|E:|Route-|WNS|DRC', line)][-10:]}
    return row


def stop_request(record, reason):
    if record.get('stop_requested_at'):
        return
    record['stop_requested_at'] = stamp()
    record['stop_reason'] = reason
    snapshot = OUT / 'before_stop'
    snapshot.mkdir()
    record['stop_snapshots'] = []
    for rel in ['RESULT.json', 'route_shell.log', 'route.tcl', 'capacity_soc.pds',
                'prj_tasks/pnr_1/place_route/run_route.log', 'prj_tasks/pnr_1/place_route/pre_route.cgs']:
        p = OUT / rel
        if p.exists():
            dest = snapshot / rel.replace('/', '_')
            shutil.copy2(p, dest)
            record['stop_snapshots'].append({'path': str(dest), 'sha256': n.sha(dest)})
    (OUT / 'STOP_REQUESTED').write_text(reason + '\n')
    persist(record)
    print('STOP_REQUESTED ' + reason, flush=True)


def run():
    gate()
    record = n.read(OUT / 'RESULT.json')
    if record['status'] != 'PREPARED_NOT_ROUTED':
        raise RuntimeError('no repeated Route')
    for name, digest in record['qualification_sha256'].items():
        if n.sha(n.EVIDENCE / name) != digest:
            raise RuntimeError('route qualification changed')
    query = "Get-CimInstance Win32_Process | Where-Object { $_.Name -match '^pds|^vsim' -and $_.ProcessId -ne 63304 } | Select-Object ProcessId,CommandLine | ConvertTo-Json -Compress"
    active = subprocess.check_output(['powershell', '-NoProfile', '-Command', query], text=True).strip()
    if active:
        raise RuntimeError('another heavy PDS/ModelSim task: ' + active)
    memory = subprocess.check_output(['powershell', '-NoProfile', '-Command',
        'Get-CimInstance Win32_OperatingSystem | Select-Object FreePhysicalMemory,TotalVisibleMemorySize | ConvertTo-Json -Compress'], text=True)
    record['memory_before'] = json.loads(memory)
    record['memory_policy'] = '8GiB free startup minimum: qualified Place peaked at 4164MB and old larger Route pre-route at 6919MB; stop on tool OOM or <1GiB free sustained 60s. Initial conservative 16GiB preflight rejected before any PDS launch; no Route was started then.'
    if record['memory_before']['FreePhysicalMemory'] < 8 * 1024 * 1024:
        persist(record)
        raise RuntimeError('less than 8GiB free for isolated Route')
    script = OUT / 'route.tcl'
    script.write_text('''open_project {%s}
set_option max_threads 16
set_option -options {input_db_file {%s} input_place_db_file {%s}} [get_actions route -of_objects [get_tasks pnr_1]]
set started [clock seconds]
launch_tasks [get_tasks pnr_1] -to_action route
for {set minute 1} {$minute <= 45} {incr minute} {
    set code [catch {wait_on_tasks [get_tasks pnr_1] -to_action route -timeout 1} message]
    puts "NATIVE_ROUTE_WAIT minute=$minute elapsed=[expr {[clock seconds]-$started}] code=$code message=$message"
    flush stdout
    if {[file exists {%s}]} {puts "NATIVE_ROUTE_STOP_REQUEST"; break}
    if {[clock seconds]-$started < $minute*60-2} {break}
}
set stop_code [catch {stop_flow -all} stop_message]
puts "NATIVE_ROUTE_STOP_FLOW code=$stop_code message=$stop_message"
save_project
exit
''' % ((OUT / 'capacity_soc.pds').as_posix(),
       (OUT / ('prj_tasks/pnr_1/device_map/' + s.TOP + '_map.adf')).as_posix(),
       (OUT / ('prj_tasks/pnr_1/place_route/' + s.TOP + '_plc.adf')).as_posix(),
       (OUT / 'STOP_REQUESTED').as_posix()))
    record.update(status='RUNNING_SINGLE_BOUNDED_NATIVE_ROUTE', started_at=stamp(), script_sha256=n.sha(script))
    started = time.monotonic()
    with (OUT / 'route_shell.log').open('wb') as stream:
        proc = subprocess.Popen([str(n.base.PDS), '-file', str(script)], cwd=OUT, stdout=stream, stderr=subprocess.STDOUT)
        record['pid'] = proc.pid
        persist(record)
        next_sample = SAMPLE
        next_memory_check = 60
        low_memory_since = None
        while proc.poll() is None:
            elapsed = time.monotonic() - started
            if elapsed >= next_memory_check:
                free_kib = int(subprocess.check_output(['powershell', '-NoProfile', '-Command',
                    '(Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory'], text=True).strip())
                record['minimum_free_memory_kib'] = min(record.get('minimum_free_memory_kib', free_kib), free_kib)
                low_memory_since = (low_memory_since if low_memory_since is not None else elapsed) if free_kib < 1024 * 1024 else None
                if low_memory_since is not None and elapsed - low_memory_since >= 60:
                    stop_request(record, 'LESS_THAN_1GIB_AVAILABLE_SUSTAINED_60S')
                next_memory_check += 60
            if elapsed >= next_sample:
                row = sample(elapsed)
                record['observations'].append(row)
                persist(record)
                print(json.dumps(row), flush=True)
                next_sample += SAMPLE
                points = [p['progress'] for p in record['observations'][-3:]]
                if len(points) == 3 and all(points) and points[-1]['unrouted'] > 1000:
                    stalled = all(all((a[k] - b[k]) / max(1, a[k]) < .01 for k in ['unrouted', 'overused'])
                        for a, b in zip(points, points[1:]))
                    if stalled:
                        stop_request(record, 'TWO_10MIN_INTERVALS_UNROUTED_AND_OVERUSE_STAGNANT')
            shell = (OUT / 'route_shell.log').read_text(errors='replace')
            if re.search(r'(?m)^E:.*(?:Route-|Fatal|out of memory)', shell, re.I):
                stop_request(record, 'UNRECOVERABLE_TOOL_ERROR_SEE_SNAPSHOT')
            if elapsed >= BUDGET:
                stop_request(record, 'HARD_45_MINUTE_BUDGET')
            if record.get('stop_requested_at') and not record.get('interrupt_attempted'):
                query = "Get-CimInstance Win32_Process | Where-Object { $_.ParentProcessId -eq %d -and $_.Name -eq 'pds_shell.exe' } | Select-Object -ExpandProperty ProcessId" % proc.pid
                workers = subprocess.check_output(['powershell', '-NoProfile', '-Command', query], text=True).split()
                record['interrupt_attempted'] = True
                if len(workers) == 1:
                    result = subprocess.run(['powershell', '-NoProfile', '-File', str(Path(__file__).with_name('interrupt_route.ps1')),
                        '-TargetPid', workers[0]], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
                    record['interrupt_exit_code'] = result.returncode
                    record['interrupt_output'] = result.stdout.decode(errors='replace')
                else:
                    record['interrupt_error'] = 'Ambiguous worker membership: no signal sent'
                persist(record)
            time.sleep(5)
    record.update(elapsed_seconds=round(time.monotonic() - started, 3), exit_code=proc.returncode,
        finished_at=stamp(), project_states=states(OUT / 'capacity_soc.pds'))
    record['observations'].append(sample(record['elapsed_seconds']))
    log = (OUT / 'route_shell.log').read_text(errors='replace')
    record['unexpected_synth_or_place'] = bool(re.search(r'Executing\s*:\s*(?:synthesize|place)\s', log))
    routed = OUT / ('prj_tasks/pnr_1/place_route/' + s.TOP + '_route.adf')
    if record['unexpected_synth_or_place']:
        record['status'] = 'FAIL_UNEXPECTED_STAGE'
    elif record['project_states'].get('Route') == 'OK' and proc.returncode == 0 and routed.exists() and not re.search(r'(?m)^E:', log):
        record['status'] = 'PASS_ROUTE_ONLY_MULTICORNER_STA_PENDING'
    elif record.get('stop_requested_at'):
        record['status'] = 'STOPPED_DIAGNOSTIC_NOT_ROUTE_PASS'
    else:
        record['status'] = 'FAIL_ROUTE_OR_TOOL_SEE_LOG'
    for p, digest in record['protected_source_files'].items():
        if n.sha(Path(p)) != digest:
            raise RuntimeError('protected source physical database changed')
    record['protected_source_hashes_unchanged'] = True
    record['artifacts'] = [{'path': str(p), 'bytes': p.stat().st_size, 'sha256': n.sha(p)}
        for p in (OUT / 'prj_tasks/pnr_1/place_route').glob('*') if p.is_file()]
    record['shell_log_sha256'] = n.sha(OUT / 'route_shell.log')
    persist(record)
    shutil.copy2(OUT / 'route_shell.log', n.EVIDENCE / 'route_shell.log')
    print(record['status'], flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['prepare', 'run'])
    args = parser.parse_args()
    (prepare if args.action == 'prepare' else run)()
