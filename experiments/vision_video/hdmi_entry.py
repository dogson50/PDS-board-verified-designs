"""Correct HDMI clock at the constraint input, on a hash-identical routed copy."""
import argparse
from pathlib import Path
import re
import shutil
import sys
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import hdmi_phase as previous
rc2, c = previous.rc2, previous.c
SOURCE = rc2.OUT
OUT = SOURCE.parent / 'hdmi_entry_r2'
EVIDENCE = c.REPO / 'evidence/C10_RC2_BOARD_READINESS_20261031'


def prepare():
    rc2.configure()
    rc2.rc.check_locked()
    OUT.mkdir(exist_ok=False)
    protected = previous.protected()
    original = SOURCE / 'constraints/board_with_tx_pins.fdc'
    text = original.read_text(encoding='utf-8-sig')
    target_line = next(line for line in text.splitlines() if line.startswith('create_generated_clock -name {hdmi_pix_pad}'))
    if target_line.count(' -invert') != 1:
        raise RuntimeError('original mismatch no longer matches')
    fixed = target_line.replace(' -invert', '')
    text = text.replace(target_line, fixed)
    board = OUT / 'board_actual_phase.fdc'
    board.write_text(text, encoding='utf-8')
    tree = ET.parse(SOURCE / 'capacity_soc.pds')
    for item in tree.iter('item'):
        if 'file' in item.attrib:
            path = Path(item.attrib['file'])
            if not path.is_absolute():
                path = (SOURCE / path).resolve()
            item.set('file', (board if path == original else path).as_posix())
    for option in tree.iter('option'):
        if option.get('name') == 'include_path':
            for item in option.iter('item'):
                path = Path(item.get('value', ''))
                if not path.is_absolute():
                    item.set('value', (SOURCE / path).resolve().as_posix())
    project = OUT / 'actual_entry.pds'
    tree.write(project, encoding='utf-8', xml_declaration=True)
    relative = Path('prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_pnr.adf')
    adf = OUT / relative
    adf.parent.mkdir(parents=True)
    shutil.copy2(SOURCE / relative, adf)
    if c.sha(adf) != c.sha(SOURCE / relative):
        raise RuntimeError('routed copy differs')
    commands = ['open_project {' + project.as_posix() + '}', 'open_design -action route_optimize']
    commands += ['source {' + (SOURCE / 'constraints' / name).as_posix() + '}' for name in
                 ['cdc_boundaries.fdc', 'irq_boundary.fdc', 'rearm_boundary.fdc', 'video_boundary_routed.fdc']]
    commands += ['export_timing_constraint -file {' + (OUT / 'effective.fdc').as_posix() + '}',
                 'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew',
                 'puts "HDMI_ACTUAL_ENTRY_COMPLETE"', 'exit']
    script = OUT / 'report.tcl'
    script.write_text('\n'.join(commands) + '\n', encoding='utf-8')
    c.write(OUT / 'PREPARED.json', {'protected': protected, 'copied_adf_sha256': c.sha(adf),
            'project_sha256': c.sha(project), 'board_sha256': c.sha(board), 'script_sha256': c.sha(script),
            'single_change': {'before': target_line, 'after': fixed},
            'hypothesis': 'Keep the original clock name/group, remove only unimplemented inversion before ADF timing initialization. No late clock replacement or additional async group.',
            'budget_seconds': 180, 'required': '27 distinct HDMI endpoints in Slow/Fast Setup/Hold; no implementation flow or original mutation'})
    previous.unchanged(protected)
    print('HDMI_ACTUAL_CONSTRAINT_ENTRY_PREPARED')


def report():
    rc2.no_other_heavy()
    prepared = c.read(OUT / 'PREPARED.json')
    previous.unchanged(prepared['protected'])
    if (OUT / 'report.json').exists():
        raise RuntimeError('do not overwrite completed attempt')
    result = c.step(OUT, 'report', [c.PDS, '-file', OUT / 'report.tcl'], 180)
    log = (OUT / 'report.log').read_text(errors='replace')
    previous.unchanged(prepared['protected'])
    if result['exit_code'] or 'HDMI_ACTUAL_ENTRY_COMPLETE' not in log:
        raise RuntimeError('read-only timing attempt failed; preserve log')
    if re.search(r'Executing\s*:\s*(compile|synthesize|place|route)\s', log):
        raise RuntimeError('unexpected physical flow')
    print('HDMI_ACTUAL_ENTRY_REPORT_COMPLETE_REQUIRES_COLLECTOR')


def entry_help():
    rc2.no_other_heavy()
    script = OUT / 'entry_help.tcl'
    if script.exists():
        raise RuntimeError('preserve command reference')
    script.write_text('open_project {' + (OUT / 'actual_entry.pds').as_posix() + '}\n'
        'help open_design\nhelp export_timing_constraint\n'
        'puts "TIMING_COMMANDS=[lsort [info commands *timing*]]"\n'
        'puts "READ_COMMANDS=[lsort [info commands *read*]]"\n'
        'puts "HDMI_ENTRY_HELP_COMPLETE"\nexit\n', encoding='utf-8')
    result = c.step(OUT, 'entry_help', [c.PDS, '-file', script], 60)
    print('ENTRY_HELP_EXIT', result['exit_code'])


def loaded_help():
    rc2.no_other_heavy()
    script = OUT / 'loaded_help.tcl'
    if script.exists():
        raise RuntimeError('preserve loaded command reference')
    script.write_text('open_project {' + (OUT / 'actual_entry.pds').as_posix() + '}\n'
        'open_design -action route_optimize\n'
        'foreach pattern {*constraint* *sdc* *design* *clock*} {puts "LOADED_$pattern=[lsort [info commands $pattern]]"}\n'
        'help set_output_delay\nhelp set_clock_latency\nhelp set_clock_sense\n'
        'puts "HDMI_LOADED_HELP_COMPLETE"\nexit\n', encoding='utf-8')
    result = c.step(OUT, 'loaded_help', [c.PDS, '-file', script], 90)
    print('LOADED_HELP_EXIT', result['exit_code'])


def reload_help():
    rc2.no_other_heavy()
    script = OUT / 'reload_help.tcl'
    if script.exists():
        raise RuntimeError('preserve reload reference')
    script.write_text('open_project {' + (OUT / 'actual_entry.pds').as_posix() + '}\n'
        'open_design -action route_optimize\n'
        'foreach pattern {*load* *constraint* *drc* *check*} {puts "AVAILABLE_$pattern=[lsort [info commands $pattern]]"}\n'
        'foreach name {reload open_design create_generated_clock set_clock_groups generate_constraint} {if {[llength [info commands $name]]} {help $name}}\n'
        'puts "HDMI_RELOAD_HELP_COMPLETE"\nexit\n', encoding='utf-8')
    result = c.step(OUT, 'reload_help', [c.PDS, '-file', script], 90)
    print('RELOAD_HELP_EXIT', result['exit_code'])


def overwrite_probe():
    rc2.no_other_heavy()
    script = OUT / 'overwrite_probe.tcl'
    if script.exists():
        raise RuntimeError('preserve overwrite probe')
    script.write_text('open_project {' + (OUT / 'actual_entry.pds').as_posix() + '}\n'
        'open_design -action route_optimize\n'
        'puts "PROBE_SUPPORTED_MUTATORS=[lsort [concat [info commands *property*] [info commands *attribute*] [info commands *reset*] [info commands *delete*]]]"\n'
        'create_generated_clock -name {hdmi_pix_pad} -add -source [get_pins {u_pll/u_gpll/gpll_inst/CLKOUT0}] [get_ports {pixclk_out}] -master_clock [get_clocks {pix_clk}] -divide_by 1\n'
        'export_timing_constraint -file {' + (OUT / 'overwrite_effective.fdc').as_posix() + '}\n'
        'puts "HDMI_OVERWRITE_PROBE_COMPLETE"\nexit\n', encoding='utf-8')
    result = c.step(OUT, 'overwrite_probe', [c.PDS, '-file', script], 90)
    print('OVERWRITE_PROBE_EXIT', result['exit_code'])


def mutation_help():
    rc2.no_other_heavy()
    script = OUT / 'mutation_help.tcl'
    if script.exists():
        raise RuntimeError('preserve mutation reference')
    script.write_text('open_project {' + (OUT / 'actual_entry.pds').as_posix() + '}\n'
        'open_design -action route_optimize\n'
        'help delete\nhelp get_property\nhelp save_constraints\n'
        'puts "HDMI_MUTATION_HELP_COMPLETE"\nexit\n', encoding='utf-8')
    result = c.step(OUT, 'mutation_help', [c.PDS, '-file', script], 90)
    print('MUTATION_HELP_EXIT', result['exit_code'])


def disable_probe():
    rc2.no_other_heavy()
    script = OUT / 'disable_probe.tcl'
    if script.exists():
        raise RuntimeError('preserve disable probe')
    script.write_text('open_project {' + (OUT / 'actual_entry.pds').as_posix() + '}\n'
        'open_design -action route_optimize\n'
        'set_clock_groups -name {pix_clk} -asynchronous -group [get_clocks {pix_clk hdmi_pix_pad}] -disable\n'
        'create_generated_clock -name {hdmi_pix_pad} -source [get_pins {u_pll/u_gpll/gpll_inst/CLKOUT0}] [get_ports {pixclk_out}] -master_clock [get_clocks {pix_clk}] -divide_by 1 -invert -disable\n'
        'export_timing_constraint -file {' + (OUT / 'disable_effective.fdc').as_posix() + '}\n'
        'puts "HDMI_DISABLE_PROBE_COMPLETE"\nexit\n', encoding='utf-8')
    result = c.step(OUT, 'disable_probe', [c.PDS, '-file', script], 90)
    print('DISABLE_PROBE_EXIT', result['exit_code'])


def source_reference():
    """Necessary-condition diagnosis, NOT forwarded-pad interface signoff."""
    rc2.no_other_heavy()
    locked = previous.protected()
    folder = OUT / 'source_reference_r2'
    folder.mkdir(exist_ok=False)
    project = folder / 'source_reference.pds'
    relative = Path('prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_pnr.adf')
    (folder / relative).parent.mkdir(parents=True)
    shutil.copy2(SOURCE / relative, folder / relative)
    tree = ET.parse(OUT / 'actual_entry.pds')
    for item in tree.iter('item'):
        if 'file' in item.attrib:
            path = Path(item.attrib['file'])
            if not path.is_absolute():
                path = (OUT / path).resolve()
            item.set('file', ((folder / relative) if path.name == relative.name else path).as_posix())
    for option in tree.iter('option'):
        if option.get('name') == 'include_path':
            for item in option.iter('item'):
                path = Path(item.get('value', ''))
                if not path.is_absolute():
                    item.set('value', (OUT / path).resolve().as_posix())
    tree.write(project, encoding='utf-8', xml_declaration=True)
    commands = ['open_project {' + project.as_posix() + '}', 'open_design -action route_optimize']
    commands += ['source {' + (SOURCE / 'constraints' / name).as_posix() + '}' for name in
                 ['cdc_boundaries.fdc', 'irq_boundary.fdc', 'rearm_boundary.fdc', 'video_boundary_routed.fdc']]
    ports = '[get_ports {r_out[*] g_out[*] b_out[*] de_out hs_out vs_out}]'
    commands += ['set_output_delay -clock [get_clocks {pix_clk}] -max 1.379 ' + ports,
                 'set_output_delay -clock [get_clocks {pix_clk}] -min -0.720 ' + ports,
                 'export_timing_constraint -file {' + (folder / 'effective.fdc').as_posix() + '}',
                 'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew',
                 'puts "HDMI_SOURCE_REFERENCE_COMPLETE"', 'exit']
    script = folder / 'report.tcl'
    script.write_text('\n'.join(commands) + '\n', encoding='utf-8')
    c.write(folder / 'SCOPE.json', {
        'qualification': 'SOURCE_REFERENCED_NECESSARY_CONDITION_NOT_PAD_SIGNOFF',
        'hypothesis': 'Same-phase launch/capture, existing output delays unchanged. Clock reference at real PLL output omits positive downstream forwarded-pad latency; a failing hold bound proves a physical correction is needed. Exact pad timing still requires a consistent generated clock.',
        'protected': locked, 'budget_seconds': 180})
    result = c.step(folder, 'report', [c.PDS, '-file', script], 180)
    previous.unchanged(locked)
    print('SOURCE_REFERENCE_EXIT', result['exit_code'])


def actual_edge_diagnosis():
    """The falling edge of the retained inverted clock is the physical rising edge."""
    rc2.no_other_heavy()
    locked = previous.protected()
    origin = OUT / 'source_reference_r2'
    folder = OUT / 'actual_edge_diagnosis'
    folder.mkdir(exist_ok=False)
    relative = Path('prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_pnr.adf')
    (folder / relative).parent.mkdir(parents=True)
    shutil.copy2(SOURCE / relative, folder / relative)
    tree = ET.parse(origin / 'source_reference.pds')
    for item in tree.iter('item'):
        if 'file' in item.attrib:
            path = Path(item.attrib['file'])
            if not path.is_absolute():
                path = (origin / path).resolve()
            item.set('file', ((folder / relative) if path.name == relative.name else path).as_posix())
    project = folder / 'actual_edge.pds'
    tree.write(project, encoding='utf-8', xml_declaration=True)
    script_text = (origin / 'report.tcl').read_text(encoding='utf-8')
    script_text = script_text.replace((origin / 'source_reference.pds').as_posix(), project.as_posix())
    script_text = script_text.replace(origin.as_posix(), folder.as_posix())
    script_text = script_text.replace('set_output_delay -clock [get_clocks {pix_clk}]',
                                     'set_output_delay -clock [get_clocks {hdmi_pix_pad}] -clock_fall')
    script_text = script_text.replace('HDMI_SOURCE_REFERENCE_COMPLETE', 'HDMI_ACTUAL_EDGE_DIAGNOSIS_COMPLETE')
    script = folder / 'report.tcl'
    script.write_text(script_text, encoding='utf-8')
    c.write(folder / 'SCOPE.json', {
        'qualification': 'DIAGNOSTIC_ACTUAL_EDGE_NOT_FINAL_CONSTRAINT_CONTRACT',
        'edge_identity': 'retained inverted generated clock falls at n*T; actual noninverted pad rises at n*T. -clock_fall selects actual sampling event without changing numeric delays or exemptions. Require rise-fall path edges, setup T, hold0 and all27 endpoints.',
        'protected': locked, 'budget_seconds': 180})
    result = c.step(folder, 'report', [c.PDS, '-file', script], 180)
    previous.unchanged(locked)
    print('ACTUAL_EDGE_DIAGNOSIS_EXIT', result['exit_code'])


def collect_edges():
    folder = OUT / 'actual_edge_diagnosis'
    scope = c.read(folder / 'SCOPE.json')
    previous.unchanged(scope['protected'])
    step = c.read(folder / 'report.json')
    log = (folder / 'report.log').read_text(errors='replace')
    if step['exit_code'] or 'HDMI_ACTUAL_EDGE_DIAGNOSIS_COMPLETE' not in log:
        raise RuntimeError('no completed timing diagnosis')
    expected = {'%s_out[%d]' % (color, bit) for color in 'rgb' for bit in range(8)} | {'de_out', 'hs_out', 'vs_out'}
    root = folder / 'design_workspace/pnr_1/route_optimize/report_path_timing/report_db'
    checks, sources = {}, {}
    for corner in ['slow', 'fast']:
        for check in ['setup', 'hold']:
            path = root / ('report_timing_' + corner + '_path_' + check + '.db')
            table = ET.parse(path).getroot().find('table')
            heads = [v.text or '' for v in table.findall('column_headers/data')]
            rows = [dict(zip(heads, [v.text or '' for v in row.findall('data')])) for row in table.findall('row')]
            rows = [r for r in rows if r['End Point'] in expected]
            if len(rows) != 27 or {r['End Point'] for r in rows} != expected:
                raise RuntimeError('actual edge endpoint coverage incomplete')
            requirement = 13.468 if check == 'setup' else 0.0
            if any(r['Launch Clock'] != 'pix_clk' or r['Capture Clock'] != 'hdmi_pix_pad'
                   or r['Clock Edges'] != 'rise-fall' or r['Exception']
                   or abs(float(r['Requirement']) - requirement) > .001 for r in rows):
                raise RuntimeError('actual sampling event/exception mismatch')
            checks[corner + '/' + check] = {'distinct_endpoints': 27,
                'worst_slack_ns': min(float(r['Slack']) for r in rows),
                'failing_endpoints': sum(float(r['Slack']) < 0 for r in rows), 'paths': rows}
            sources[str(path)] = c.sha(path)
    c.write(EVIDENCE / 'HDMI_ACTUAL_EDGE_DIAGNOSIS.json', {
        'status': 'FAIL_ACTUAL_SAME_PHASE_HOLD_PHYSICAL_CORRECTION_REQUIRED',
        'scope': scope, 'checks': checks, 'source_sha256': sources,
        'report_log_sha256': c.sha(folder / 'report.log'),
        'not_final_constraint_contract': True,
        'decision': 'Create one isolated actual inverted forwarded-clock candidate. Keep OSD/data posedge launch, unchanged numeric IO budgets and all original functionality. Require new mapped inversion, actual27 Slow/Fast endpoint checks, and new route; old RC2 remains frozen.'})
    print('HDMI_ACTUAL_EDGE_27X4_COMPLETE_HOLD_FAIL', {k: v['worst_slack_ns'] for k, v in checks.items()})


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['prepare', 'report', 'entry_help', 'loaded_help', 'reload_help', 'overwrite_probe', 'mutation_help', 'disable_probe', 'source_reference', 'actual_edge', 'collect_edges'])
    args = parser.parse_args()
    {'prepare': prepare, 'report': report, 'entry_help': entry_help, 'loaded_help': loaded_help,
     'reload_help': reload_help, 'overwrite_probe': overwrite_probe, 'mutation_help': mutation_help,
     'disable_probe': disable_probe, 'source_reference': source_reference,
     'actual_edge': actual_edge_diagnosis, 'collect_edges': collect_edges}[args.action]()
