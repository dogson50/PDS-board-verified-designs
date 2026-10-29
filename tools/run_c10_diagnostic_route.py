"""Resume the exact placed fanout128 SoC once, in an isolated bounded Route."""
import argparse
from datetime import datetime
import json
from pathlib import Path
import re
import shutil
import subprocess
import time
import xml.etree.ElementTree as ET

from run_c10_boot_placement import PDS, REPO, TOP, sha, states, write

ROOT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1')
SOURCE = ROOT / 'soc_synth_initialized'
OUT = ROOT / 'diagnostic_route_r1'
EVIDENCE = REPO / 'evidence/C10_DIAGNOSTIC_ROUTE_20261029'
EXPECTED = {
    'prj_tasks/syn_1/synthesize/' + TOP + '_syn.adf':
        'c6367d85da54cd81f1c9e13c9ae11a6a71ca0a6b6c894f3ee622cc3e171cb634',
    'prj_tasks/pnr_1/place_route/' + TOP + '_plc.adf':
        '6c96dce6c0707bac859565bed88f46eb9b609efd96dfa232068afecdd8a314a6',
}


def verify():
    for relative, digest in EXPECTED.items():
        if sha(SOURCE / relative) != digest:
            raise RuntimeError('qualified database changed: ' + relative)
    current = states(SOURCE / 'capacity_soc.pds')
    if any(current.get(key) != 'OK' for key in ['Synthesize', 'Device Map', 'Place']):
        raise RuntimeError('qualified physical stages not complete')
    if current.get('Route') != 'INIT':
        raise RuntimeError('original route already started')


def prepare():
    verify()
    OUT.mkdir(exist_ok=False)
    EVIDENCE.mkdir(exist_ok=True)
    for folder in ['device_map', 'place_route']:
        src = SOURCE / 'prj_tasks/pnr_1' / folder
        if any(p.is_symlink() for p in src.rglob('*')):
            raise RuntimeError('linked physical input')
        shutil.copytree(src, OUT / 'prj_tasks/pnr_1' / folder, copy_function=shutil.copy2)
    syn = OUT / 'prj_tasks/syn_1/synthesize'
    syn.mkdir(parents=True)
    shutil.copy2(SOURCE / next(iter(EXPECTED)), syn / (TOP + '_syn.adf'))
    tree = ET.parse(SOURCE / 'capacity_soc.pds')
    inputs = []
    # Preserve task state and relative local PNR outputs. All other inputs/outputs
    # resolve to the original immutable files; synthesis is never relaunched.
    for node in tree.iter():
        for key in ['file', 'name']:
            value = node.get(key, '')
            if not value or not (key == 'file' or node.tag == 'file'):
                continue
            path = (SOURCE / value).resolve()
            relative = value.replace('\\', '/')
            local = relative.startswith('prj_tasks/pnr_1/') or relative in EXPECTED
            if not local:
                node.set(key, path.as_posix())
            if path.is_file() and not relative.startswith('prj_tasks/'):
                inputs.append({'path': str(path), 'sha256': sha(path)})
        if node.tag == 'option' and node.get('name') == 'include_path':
            for item in node.findall('./list/item'):
                item.set('value', (SOURCE / item.get('value')).resolve().as_posix())
    project = OUT / 'capacity_soc.pds'
    tree.write(project, encoding='UTF-8', xml_declaration=True)
    if states(project) != states(SOURCE / 'capacity_soc.pds'):
        raise RuntimeError('task state changed while cloning')
    for relative, digest in EXPECTED.items():
        if sha(OUT / relative) != digest:
            raise RuntimeError('copy hash mismatch')
    record = {
        'status': 'PREPARED_NOT_ROUTED', 'scope': 'SINGLE_BOUNDED_ROUTE_NOT_STA_BITSTREAM_BOARD',
        'created_at': datetime.now().astimezone().isoformat(),
        'source': str(SOURCE), 'directory': str(OUT),
        'source_project_sha256': sha(SOURCE / 'capacity_soc.pds'),
        'source_databases': EXPECTED, 'inputs': inputs,
        'resources': {'lut': 102318, 'ff': 100719, 'lutram': 9521, 'drm': 392.5, 'apm': 569},
        'cpu_hz': 125000000, 'npu_hz': 50000000, 'enable_npu': 1,
        'budget_seconds': 2400, 'sample_seconds': 600, 'seed': 5,
        'stop_rule': 'Hard 40min, unrecoverable error, or two successive 10min segments with <1% unrouted improvement and >1000 remaining; native stop_flow in isolated shell.',
        'observations': [], 'synthesis_allowed': False, 'place_allowed': False,
    }
    write(OUT / 'RESULT.json', record)
    write(EVIDENCE / 'RESULT.json', record)
    print('PREPARED_EXACT_PLACED_INPUT ' + str(OUT), flush=True)


def sample(elapsed):
    router = OUT / 'prj_tasks/pnr_1/place_route'
    logs = [p for p in router.glob('*.log') if 'place' not in p.name]
    logs += [OUT / 'route_shell.log']
    selected = []
    for path in logs:
        if path.exists():
            lines = path.read_text(errors='replace').splitlines()
            relevant = [line for line in lines if re.search(
                r'unrout|over.?us|congest|iteration|Route-|rout.+net|DRC|WNS|TNS', line, re.I)]
            selected.append({'path': str(path), 'bytes': path.stat().st_size,
                             'last_lines': relevant[-15:]})
    return {'elapsed_seconds': round(elapsed, 1), 'logs': selected}


def run():
    verify()
    record = json.loads((OUT / 'RESULT.json').read_text())
    if record['status'] != 'PREPARED_NOT_ROUTED':
        raise RuntimeError('refusing a repeated Route')
    sd = json.loads((REPO / 'evidence/C10_SD_CPU_PAYLOAD_20261029/RESULT.json').read_text())
    if sd['status'] != 'PASS_CPU_SD_RAW_LBA_DDR_MODEL_CRC_WITH_TWO_NEGATIVES':
        raise RuntimeError('CPU SD qualification incomplete')
    script = OUT / 'route.tcl'
    script.write_text('''open_project {%s}
set_option max_threads 16
set_option -options {input_db_file {%s} input_place_db_file {%s}} [get_actions route -of_objects [get_tasks pnr_1]]
set started [clock seconds]
launch_tasks [get_tasks pnr_1] -to_action route
for {set minute 1} {$minute <= 40} {incr minute} {
    set wait_code [catch {wait_on_tasks [get_tasks pnr_1] -to_action route -timeout 1} message]
    puts "ROUTE_BUDGET minute=$minute elapsed=[expr {[clock seconds]-$started}] code=$wait_code message=$message"
    flush stdout
    if {[file exists {%s}]} {puts "ROUTE_STOP_REQUESTED"; break}
    # PDS warning UiCommand-4229 returns Tcl0 on timeout. The call duration,
    # not catch==0, distinguishes a completed wait from a full-minute wait.
    if {[clock seconds]-$started < $minute*60-2} {break}
}
set stop_code [catch {stop_flow -all} stop_message]
puts "ROUTE_NATIVE_STOP code=$stop_code message=$stop_message"
save_project
exit
''' % ((OUT / 'capacity_soc.pds').as_posix(),
       (OUT / 'prj_tasks/pnr_1/device_map' / (TOP + '_map.adf')).as_posix(),
       (OUT / 'prj_tasks/pnr_1/place_route' / (TOP + '_plc.adf')).as_posix(),
       (OUT / 'STOP_REQUESTED').as_posix()), encoding='utf-8')
    record['status'] = 'RUNNING_ROUTE_DIAGNOSTIC'
    record['started_at'] = datetime.now().astimezone().isoformat()
    started = time.monotonic()
    with (OUT / 'route_shell.log').open('wb') as stream:
        proc = subprocess.Popen([str(PDS), '-file', str(script)], cwd=OUT,
                                stdout=stream, stderr=subprocess.STDOUT)
        record['pid'] = proc.pid
        write(OUT / 'RESULT.json', record)
        write(EVIDENCE / 'RESULT.json', record)
        next_sample = 600
        while proc.poll() is None:
            elapsed = time.monotonic() - started
            if elapsed >= next_sample:
                row = sample(elapsed)
                record['observations'].append(row)
                write(OUT / 'RESULT.json', record)
                write(EVIDENCE / 'RESULT.json', record)
                print(json.dumps(row), flush=True)
                next_sample += 600
            if elapsed >= 2400 and not (OUT / 'STOP_REQUESTED').exists():
                (OUT / 'STOP_REQUESTED').write_text('HARD_40_MINUTE_BUDGET\n')
            if elapsed >= 2400 and not record.get('console_fallback_attempted'):
                # stop_flow is a flow-local command; some batch task parents
                # return Tcl1 without stopping their Route worker.
                query = ('Get-CimInstance Win32_Process | Where-Object { $_.ParentProcessId -eq '
                         + str(proc.pid) + " -and $_.Name -eq 'pds_shell.exe' } | Select-Object -ExpandProperty ProcessId")
                workers = subprocess.check_output(['powershell','-NoProfile','-Command',query],text=True).split()
                record['console_fallback_attempted'] = True
                if len(workers) == 1:
                    helper = REPO / 'tools/interrupt_c10_route_console.ps1'
                    result = subprocess.run(['powershell','-NoProfile','-File',str(helper),
                                             '-TargetPid',workers[0],'-Execute'],timeout=30,
                                            stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
                    record['console_fallback_exit_code'] = result.returncode
                    record['console_fallback_pid'] = int(workers[0])
                else:
                    record['console_fallback_error'] = 'Ambiguous worker membership; no signal sent.'
                write(OUT / 'RESULT.json',record)
            time.sleep(5)
    record['elapsed_seconds'] = round(time.monotonic() - started, 3)
    record['exit_code'] = proc.returncode
    record['project_states'] = states(OUT / 'capacity_soc.pds')
    record['observations'].append(sample(record['elapsed_seconds']))
    text = (OUT / 'route_shell.log').read_text(errors='replace')
    record['unexpected_synthesis_or_place'] = bool(re.search(
        r'Executing\s*:\s*(?:synthesize|place)\s', text))
    if record['unexpected_synthesis_or_place']:
        record['status'] = 'FAIL_UNEXPECTED_STAGE'
    elif record['project_states'].get('Route') == 'OK' and proc.returncode == 0:
        record['status'] = 'PASS_ROUTE_ONLY_STA_PENDING'
    elif (OUT / 'STOP_REQUESTED').exists() or record['elapsed_seconds'] >= 2390:
        record['status'] = 'STOPPED_DIAGNOSTIC_NOT_FINAL_ROUTE_FAIL'
    else:
        record['status'] = 'FAIL_ROUTE_OR_TOOL_SEE_RAW_LOG'
    verify()
    record['protected_source_hashes_unchanged'] = True
    record['artifacts'] = [{'path': str(p), 'bytes': p.stat().st_size, 'sha256': sha(p)}
                           for p in (OUT / 'prj_tasks/pnr_1/place_route').glob('*') if p.is_file()]
    write(OUT / 'RESULT.json', record)
    write(EVIDENCE / 'RESULT.json', record)
    shutil.copy2(OUT / 'route_shell.log', EVIDENCE / 'route_shell.log')
    print(record['status'], flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--prepare', action='store_true')
    parser.add_argument('--run', action='store_true')
    args = parser.parse_args()
    if args.prepare:
        prepare()
    if args.run:
        run()
