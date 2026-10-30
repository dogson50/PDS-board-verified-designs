"""Inspect the matched optimized design without running implementation or bitgen."""
import argparse
import re
import subprocess
from pathlib import Path

import implementation as imp
import run as c
import scf_entry as se


OUT = c.OUT / 'postroute_audit_r1'


def collect():
    c.verify()
    qualified = c.read(c.EVIDENCE / 'STA_CLOSURE_MATRIX.json')
    adf = qualified['optimized_database']
    if c.sha(adf['path']) != adf['sha256']:
        raise RuntimeError('optimized ADF changed')
    physical = Path(adf['path']).parent
    sources = [physical / name for name in [
        'run_route.log', 'run_route_optimize.log',
        c.TOP + '.ror', c.TOP + '_prr_route_optimize.prt']]
    route, optimize, io, pins = [p.read_text(errors='replace') for p in sources]
    final = re.findall(r'Unrouted nets at iteration \d+[^:]*:\s*(\d+)', route)
    overlap = re.findall(r'Number of Nodes with overlaps[^:]*:\s*(\d+)', route)
    diagnostics = [line for text in [route, optimize] for line in text.splitlines()
                   if re.match(r'^[ECW]:', line)]
    bindings = []
    for line in pins.splitlines():
        fields = line.split('|')
        if len(fields) == 7 and fields[4]:
            bindings.append(dict(zip(['pad', 'site', 'bank', 'pin_name',
                                      'port', 'direction', 'constrained'], fields)))
    if not bindings:
        raise RuntimeError('missing physical pin report')
    unbound = [v for v in bindings if v['constrained'] != 'YES']
    if len({v['pad'] for v in bindings}) != len(bindings):
        raise RuntimeError('duplicate occupied physical pad')
    status = 'PASS_REPORTED_ROUTE_AND_PIN_BINDINGS_NOT_INDEPENDENT_DRC'
    if not final or int(final[-1]) or not overlap or int(overlap[-1]) or diagnostics:
        status = 'FAIL_REPORTED_ROUTE_AUDIT'
    board = c.REPO / 'designs/v0.5.0-cpu-ethernet-hdmi-integrated/constraints/ethernet.fdc'
    board_text = board.read_text(encoding='utf-8-sig')
    expected = dict(re.findall(r'define_attribute \{p:(phy0_txd\[\d\])\} \{PAP_IO_LOC\} \{([^}]+)\}', board_text))
    mismatches = [dict(v, expected_pad=expected[v['port']]) for v in bindings
                  if v['port'] in expected and v['pad'] != expected[v['port']]]
    if unbound or mismatches:
        status = 'BLOCKED_UNBOUND_BOARD_PORTS_REPORTED_ROUTING_COMPLETE'
    result = {
        'status': status, 'optimized_database': adf,
        'route_final_unrouted': int(final[-1]) if final else None,
        'route_final_node_overlaps': int(overlap[-1]) if overlap else None,
        'hold_optimized_success': 'has been routed successfully' in optimize,
        'pin_bindings': bindings, 'pin_count': len(bindings),
        'unbound_ports': unbound, 'board_pin_mismatches': mismatches,
        'board_binding_provenance': {'path': str(board), 'sha256': c.sha(board),
                                     'expected_tx_pads': expected},
        'diagnostics': diagnostics,
        'sources': {str(p): c.sha(p) for p in sources},
        'limit': 'Router-reported connectivity and actual pin allocation only; no independent electrical DRC, external IO timing signoff, bitstream or BOARD claim.'}
    probe = OUT / 'probe.json'
    if probe.exists():
        result['command_probe'] = c.read(probe)
    c.write(c.EVIDENCE / 'POSTROUTE_AUDIT.json', result)
    print(status, 'pins', len(bindings))


def probe():
    imp.no_other_heavy()
    active = subprocess.check_output(['powershell', '-NoProfile', '-Command',
        "Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'wsl.exe' -and $_.CommandLine -match '/tmp/c10-.*obj/sim' } | Select-Object -ExpandProperty ProcessId"], text=True)
    if active.strip():
        raise RuntimeError('CPU simulation still running; do not overlap design loading')
    c.verify()
    if OUT.exists():
        raise RuntimeError('single read-only capability probe only')
    OUT.mkdir()
    adf = c.read(c.EVIDENCE / 'STA_CLOSURE_MATRIX.json')['optimized_database']
    protected = {adf['path']: adf['sha256'], str(se.PROJECT): c.sha(se.PROJECT)}
    script = OUT / 'probe.tcl'
    script.write_text('open_project {' + se.PROJECT.as_posix() + '}\n'
        'open_design -action route_optimize\n'
        'foreach pattern {*drc* *check* *verify* *report*} {\n'
        ' puts "CLOSURE_AVAILABLE_COMMANDS $pattern [lsort [info commands $pattern]]"\n'
        '}\nputs "CLOSURE_READONLY_PROBE_COMPLETE"\nexit\n')
    step = c.step(OUT, 'probe', [c.PDS, '-file', script], 120)
    text = (OUT / 'probe.log').read_text(errors='replace')
    commands = re.findall(r'^CLOSURE_AVAILABLE_COMMANDS (\S+) (.*)$', text, re.M)
    errors = [v for v in text.splitlines() if v.startswith(('E:', 'C:'))]
    for path, digest in protected.items():
        if c.sha(path) != digest:
            raise RuntimeError('read-only probe mutated protected input')
    row = dict(step, status='COMPLETE_CAPABILITY_PROBE_NOT_DRC' if
        step['exit_code'] == 0 and not errors and 'CLOSURE_READONLY_PROBE_COMPLETE' in text
        else 'FAIL_CAPABILITY_PROBE', commands=dict(commands), errors=errors,
        script_sha256=c.sha(script), protected_unchanged=protected)
    c.write(OUT / 'probe.json', row)
    print(row['status'], row['commands'])
    collect()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['collect', 'probe'])
    args = parser.parse_args()
    collect() if args.stage == 'collect' else probe()
