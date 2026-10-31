"""Isolated read-only RC2 forwarded-clock audit; no flow, save or RTL edit."""
import argparse
from pathlib import Path
import re
import shutil
import sys
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import rc2
c = rc2.c
SOURCE = rc2.OUT
OUT = SOURCE.parent / 'hdmi_phase_audit_r1'
EVIDENCE = rc2.EVIDENCE / 'HDMI_PHASE_AUDIT.json'


def protected():
    row = c.read(rc2.EVIDENCE / 'RESULT.json')
    files = [Path(v['path']) for v in row['artifacts']]
    files += [SOURCE / 'capacity_soc.pds', SOURCE / 'constraints/board_with_tx_pins.fdc',
              rc2.EVIDENCE / 'TIMING.json']
    files += list((SOURCE / 'design_workspace/pnr_1/route_optimize/report_path_timing/report_db').glob('*'))
    return {str(p): c.sha(p) for p in files if p.is_file()}


def unchanged(expected):
    for path, digest in expected.items():
        if c.sha(path) != digest:
            raise RuntimeError('protected physical/report input changed: ' + path)
    rc2.configure()
    rc2.rc.check_locked()


def prepare():
    OUT.mkdir(exist_ok=False)
    baseline = protected()
    root = ET.parse(SOURCE / 'capacity_soc.pds')
    for item in root.iter('item'):
        if 'file' in item.attrib:
            path = Path(item.attrib['file'])
            if not path.is_absolute():
                item.set('file', (SOURCE / path).resolve().as_posix())
    for option in root.iter('option'):
        if option.get('name') == 'include_path':
            for item in option.iter('item'):
                path = Path(item.get('value', ''))
                if not path.is_absolute():
                    item.set('value', (SOURCE / path).resolve().as_posix())
    project = OUT / 'readonly.pds'
    root.write(project, encoding='utf-8', xml_declaration=True)
    script = OUT / 'query.tcl'
    commands = ['open_project {' + project.as_posix() + '}', 'open_design -action route_optimize']
    for name in ['report_path_timing', 'report_timing', 'create_generated_clock', 'remove_clock', 'remove_generated_clock', 'reset_timing', 'get_property']:
        commands += ['puts "BEGIN_HELP_' + name + '"', 'catch {help ' + name + '} message', 'puts $message']
    commands += ['puts "PIX_MASTER=[get_clocks pix_clk]"', 'puts "PIX_PAD=[get_clocks hdmi_pix_pad]"',
                 'puts "PIX_PLL_PIN=[get_pins u_pll/u_gpll/gpll_inst/CLKOUT0]"',
                 'puts "PIX_PAD_PORT=[get_ports pixclk_out]"', 'puts "HDMI_PHASE_QUERY_COMPLETE"', 'exit']
    script.write_text('\n'.join(commands) + '\n', encoding='utf-8')
    c.write(OUT / 'PREPARED.json', {'status': 'PREPARED_READ_ONLY_NO_FLOW', 'protected': baseline,
        'project': str(project), 'project_sha256': c.sha(project),
        'scope': 'Clone XML with absolute read-only original inputs. Timing reports go to isolated clone design_workspace. No launch/place/route/save command.'})
    unchanged(baseline)
    print('HDMI_PHASE_QUERY_PREPARED_NOT_EXECUTED')


def run(stage):
    rc2.no_other_heavy()
    m = c.read(OUT / 'PREPARED.json')
    unchanged(m['protected'])
    if (OUT / (stage + '.json')).exists():
        raise RuntimeError('preserve prior attempt; do not overwrite')
    script = OUT / (stage + '.tcl')
    result = c.step(OUT, stage, [c.PDS, '-file', script], 180)
    unchanged(m['protected'])
    log = (OUT / (stage + '.log')).read_text(errors='replace')
    if result['exit_code'] or ('HDMI_PHASE_' + stage.upper() + '_COMPLETE') not in log:
        raise RuntimeError('preserve first diagnosis failure')
    if re.search(r'Executing\s*:\s*(?:compile|synthesize|place|route)\s', log):
        raise RuntimeError('unexpected implementation flow')
    if stage == 'query' and ('PIX_PLL_PIN=\n' in log or 'E: Flow-0160' in log):
        c.write(OUT / 'QUERY_LIMIT.json', {'status': 'HELP_ONLY_NOT_ENDPOINT_PASS',
            'reason': 'Unsupported remove_clock help poisoned later queries; clone also needs a local ADF. Original files unchanged. Help advertises overwrite, but the separately preserved sta attempt rejects same-name clock redefinition.',
            'query_log_sha256': c.sha(OUT / 'query.log')})
        print('HDMI_PHASE_HELP_ONLY_NO_ENDPOINT_QUALIFICATION')
        return
    print('HDMI_PHASE_' + stage.upper() + '_COMPLETE_ORIGINALS_UNCHANGED')


def prepare_sta():
    m = c.read(OUT / 'PREPARED.json')
    unchanged(m['protected'])
    target = OUT / 'prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_pnr.adf'
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists() or (OUT / 'sta.tcl').exists():
        raise RuntimeError('preserve existing diagnostic copy')
    source = SOURCE / target.relative_to(OUT)
    shutil.copy2(source, target)
    if c.sha(target) != c.sha(source):
        raise RuntimeError('routed copy differs')
    commands = ['open_project {' + (OUT / 'readonly.pds').as_posix() + '}', 'open_design -action route_optimize']
    commands += ['source {' + (SOURCE / 'constraints' / name).as_posix() + '}' for name in
                 ['cdc_boundaries.fdc', 'irq_boundary.fdc', 'rearm_boundary.fdc', 'video_boundary_routed.fdc']]
    commands += ['puts "PIX_MASTER=[get_clocks pix_clk]"', 'puts "PIX_PAD=[get_clocks hdmi_pix_pad]"',
        'puts "PIX_PLL_PIN=[get_pins u_pll/u_gpll/gpll_inst/CLKOUT0]"', 'puts "PIX_PAD_PORT=[get_ports pixclk_out]"',
        'create_generated_clock -name {hdmi_pix_pad} -source [get_pins {u_pll/u_gpll/gpll_inst/CLKOUT0}] [get_ports {pixclk_out}] -master_clock [get_clocks {pix_clk}] -divide_by {1}',
        'set_output_delay -clock [get_clocks {hdmi_pix_pad}] -max 1.379 [get_ports {r_out[*] g_out[*] b_out[*] de_out hs_out vs_out}]',
        'set_output_delay -clock [get_clocks {hdmi_pix_pad}] -min -0.720 [get_ports {r_out[*] g_out[*] b_out[*] de_out hs_out vs_out}]',
        'export_timing_constraint -file {' + (OUT / 'actual_phase_effective.fdc').as_posix() + '}',
        'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew',
        'puts "HDMI_PHASE_STA_COMPLETE"', 'exit']
    (OUT / 'sta.tcl').write_text('\n'.join(commands) + '\n', encoding='utf-8')
    c.write(OUT / 'STA_PREPARED.json', {'copied_adf': str(target), 'sha256': c.sha(target),
        'source_adf': str(source), 'hypothesis': 'Actual noninverted forwarded clock must replace fictional -invert, keeping original IO numeric budgets unchanged.',
        'script_sha256': c.sha(OUT / 'sta.tcl'), 'budget_seconds': 180,
        'stop': 'No implementation flow or source save. Fail on missing clocks/pins, new tool errors, protected hash change or incomplete corner reports.'})
    unchanged(m['protected'])
    print('HDMI_PHASE_STA_PREPARED_WITH_HASH_IDENTICAL_LOCAL_ROUTED_ADF')


def prepare_actual():
    m = c.read(OUT / 'PREPARED.json')
    unchanged(m['protected'])
    target = OUT / 'sta_actual.tcl'
    if target.exists():
        raise RuntimeError('preserve named-clock diagnosis')
    text = (OUT / 'sta.tcl').read_text(encoding='utf-8')
    text = text.replace('hdmi_pix_pad', 'hdmi_pix_pad_actual')
    text = text.replace('export_timing_constraint',
        'set_clock_groups -name {pix_clk} -asynchronous -group [get_clocks {pix_clk hdmi_pix_pad hdmi_pix_pad_actual}]\nexport_timing_constraint')
    text = text.replace('HDMI_PHASE_STA_COMPLETE', 'HDMI_PHASE_STA_ACTUAL_COMPLETE')
    target.write_text(text, encoding='utf-8')
    print('ACTUAL_NAMED_CLOCK_DIAGNOSIS_PREPARED_ORIGINAL_CLOCK_RECORD_RETAINED')


def prepare_report():
    m = c.read(OUT / 'PREPARED.json')
    unchanged(m['protected'])
    target = OUT / 'sta_report.tcl'
    if target.exists():
        raise RuntimeError('preserve completed preparation')
    text = (OUT / 'sta_actual.tcl').read_text(encoding='utf-8')
    # A new name replaces the pad clock; PDS forbids redefining the old
    # clock-group object. Existing internal groups remain unchanged.
    text = '\n'.join(line for line in text.splitlines() if not line.startswith('set_clock_groups')) + '\n'
    text = text.replace('HDMI_PHASE_STA_ACTUAL_COMPLETE', 'HDMI_PHASE_STA_REPORT_COMPLETE')
    target.write_text(text, encoding='utf-8')
    print('ACTUAL_CLOCK_REPORT_PREPARED_NO_GROUP_REDEFINITION')


def prepare_commands():
    target = OUT / 'commands.tcl'
    if target.exists():
        raise RuntimeError('preserve command inventory')
    target.write_text('open_project {' + (OUT / 'readonly.pds').as_posix() + '}\n'
        'open_design -action route_optimize\n'
        'foreach pattern {*clock* *reset* *remove* *unset* *drc* *check*} {puts "SUPPORTED_$pattern=[lsort [info commands $pattern]]"}\n'
        'help set_clock_groups\nhelp get_property\n'
        'puts "HDMI_PHASE_COMMANDS_COMPLETE"\nexit\n', encoding='utf-8')
    print('READ_ONLY_COMMAND_INVENTORY_PREPARED')


def prepare_related():
    target = OUT / 'sta_related.tcl'
    if target.exists():
        raise RuntimeError('preserve final related-clock diagnosis')
    reports = OUT / 'design_workspace/pnr_1/route_optimize/report_path_timing/report_db'
    archive = OUT / 'no_hdmi_paths_report'
    shutil.copytree(reports, archive)
    c.write(OUT / 'NO_HDMI_PATHS.json', {'status': 'FAIL_DIAGNOSTIC_COVERAGE_NOT_TIMING_PASS',
        'reason': 'Replacing the generated pad clock by a new name retained the original asynchronous-group exclusion. No pix_clk to actual-pad pair exists; tool exit0 is not interface PASS.',
        'sources': {str(p): c.sha(p) for p in archive.glob('*.db')}})
    text = (OUT / 'sta_report.tcl').read_text(encoding='utf-8')
    text = text.replace('export_timing_constraint',
        'set_clock_groups -name {hdmi_actual_related_audit} -asynchronous -allow_paths -group [get_clocks {pix_clk}] -group [get_clocks {hdmi_pix_pad_actual}]\nexport_timing_constraint')
    text = text.replace('HDMI_PHASE_STA_REPORT_COMPLETE', 'HDMI_PHASE_STA_RELATED_COMPLETE')
    target.write_text(text, encoding='utf-8')
    print('RELATED_PAD_CLOCK_DIAGNOSIS_PREPARED_SUPPORTED_ALLOW_PATHS_NO_NEW_EXCEPTIONS')


def collect():
    """Qualify endpoint coverage separately from a successful tool exit."""
    rc2.no_other_heavy()
    manifest = c.read(OUT / 'PREPARED.json')
    unchanged(manifest['protected'])
    evidence = {}

    def source(path):
        evidence[str(path)] = c.sha(path)
        return path.read_text(encoding='utf-8-sig', errors='replace')

    def rows(path, nested=False):
        source(path)
        table = ET.parse(path).getroot().find('table')
        heads = [item.text or '' for item in table.findall('./column_headers/data')]
        return [dict(zip(heads, [v.text or '' for v in row.findall('data')]))
                for row in (table.iter('row') if nested else table.findall('row'))]

    top = SOURCE / 'source/colorbar2hdmi_ddr_test_125.sv'
    osd = SOURCE / 'source/vision_detection_osd.sv'
    board = SOURCE / 'constraints/board_with_tx_pins.fdc'
    boot = c.read(rc2.EVIDENCE / 'BOOT_INIT.json')
    netlist = Path(boot['netlist'])
    if c.sha(netlist) != boot['netlist_sha256']:
        raise RuntimeError('original mapped netlist changed')
    top_text, osd_text, fdc, mapped = [source(p) for p in [top, osd, board, netlist]]
    pad = re.search(r'\bpixclk_out_obuf\s*\(\s*\.O\s*\(pixclk_out\),\s*\.I\s*\(nt_pixclk_out\)\);', mapped)
    if (not re.search(r'assign\s+pixclk_out\s*=\s*pix_clk\s*;', top_text)
            or 'always @(posedge pclk or negedge prst_n)' not in osd_text or not pad
            or not re.search(r'\.CLKOUT0\s*\(nt_pixclk_out\),\s*\.CLKOUT0N\s*\(\)', mapped)
            or not re.search(r'create_generated_clock[^\n]*hdmi_pix_pad[^\n]*-invert', fdc)):
        raise RuntimeError('phase mismatch evidence changed; do not reuse conclusion')
    facts = []
    for path, text, pattern in [(top, top_text, r'assign\s+pixclk_out'),
                                (osd, osd_text, r'always @\(posedge pclk|de_o<=de_i|rgb_o<=de_i'),
                                (board, fdc, r'create_generated_clock.*hdmi_pix_pad|set_output_delay.*hdmi_pix_pad|set_clock_groups -name pix_clk'),
                                (netlist, mapped, r'^\s*pixclk_out_obuf\s*\(|^\s*\.I\s*\(nt_pixclk_out\)|^\s*\.CLKOUT0\s*\(nt_pixclk_out\)')]:
        facts += [{'path': str(path), 'line': n, 'text': line.strip()}
                  for n, line in enumerate(text.splitlines(), 1) if re.search(pattern, line)]
    attempts = {}
    for name in ['query', 'sta', 'sta_actual', 'sta_report', 'commands', 'sta_related']:
        step = c.read(OUT / (name + '.json'))
        log = source(OUT / (name + '.log'))
        source(OUT / (name + '.tcl'))
        errors = [line[:500] for line in log.splitlines() if line.startswith('E:')]
        status = ('HELP_ONLY_NOT_ENDPOINT_PASS' if name == 'query' else
                  'FAIL_TOOL_DIAGNOSIS' if step['exit_code'] or errors else
                  'SUPPORTED_COMMAND_INVENTORY_ONLY' if name == 'commands' else
                  'REPORT_COMPLETE_REQUIRES_ENDPOINT_COVERAGE')
        attempts[name] = {'process': step, 'qualification': status, 'errors': errors[:8]}
    root = OUT / 'design_workspace/pnr_1/route_optimize/report_path_timing/report_db'
    clocks = rows(root / 'report_timing_clock_summary.db', nested=True)
    actual = [r for r in clocks if r['Clock Name'] == 'hdmi_pix_pad_actual']
    if len(actual) != 1 or float(actual[0]['Rise']) != 0:
        raise RuntimeError('actual noninverted clock absent from report')
    original = c.read(rc2.EVIDENCE / 'TIMING.json')
    expected = ['%s_out[%d]' % (color, bit) for color in 'rgb' for bit in range(8)] + ['de_out', 'hs_out', 'vs_out']
    coverage, invalid_original = {}, {}
    for corner in ['slow', 'fast']:
        for check in ['setup', 'hold']:
            key = corner + '/' + check
            selected = [r for r in rows(root / ('report_timing_' + corner + '_' + check + '.db'))
                        if r['Launch Clock'] == 'pix_clk' and r['Capture Clock'] == 'hdmi_pix_pad_actual']
            coverage[key] = {'summaries': selected,
                             'endpoints': sum(int(r['Total Endpoints']) for r in selected),
                             'expected_endpoints': len(expected)}
            invalid_original[key] = [r for r in original['summaries'][key]
                                    if r['Launch Clock'] == 'pix_clk' and r['Capture Clock'] == 'hdmi_pix_pad']
    for folder in [root, OUT / 'no_hdmi_paths_report']:
        for path in folder.glob('*.db'):
            evidence[str(path)] = c.sha(path)
    for path in [OUT / 'actual_phase_effective.fdc', OUT / 'NO_HDMI_PATHS.json',
                 OUT / 'PREPARED.json', rc2.EVIDENCE / 'TIMING.json', rc2.EVIDENCE / 'BOOT_INIT.json']:
        evidence[str(path)] = c.sha(path)
    complete = all(r['endpoints'] == len(expected) for r in coverage.values())
    if complete:
        raise RuntimeError('new complete coverage needs an explicit timing decision, not this preserved no-path diagnosis')
    unchanged(manifest['protected'])
    c.write(EVIDENCE, {
        'status': 'BLOCKED_IMPLEMENTED_CLOCK_PHASE_MISMATCH_AND_DIAGNOSTIC_ENDPOINT_COVERAGE_FAIL',
        'physical_mutation': False, 'protected_inputs_unchanged': True,
        'proof': facts, 'expected_ports': expected, 'actual_report_clock': actual[0],
        'coverage': coverage, 'actual_phase_external_sta': 'NOT_QUALIFIED_NO_HDMI_PATHS',
        'old_phase_report': {'qualification': 'INVALID_FOR_EXTERNAL_SIGNOFF_UNIMPLEMENTED_HALF_CYCLE',
                             'summaries': invalid_original},
        'attempts': attempts, 'source_sha256': evidence,
        'diagnostic_limit': 'New clock is present with rise0/fall6.734ns. PDS still omits pix_clk-to-pad endpoints after the supported allow_paths attempt; exported group omits allow_paths. Do not infer real WNS/TNS or PASS from exit0. No more tool-option retries this round.',
        'peripheral_contract': 'MS7210 B/0 PDF13-14 SDR rising edge, setup0.879ns/hold0.22ns (simulated characterization). Current public register information does not establish a sampling-edge override. PCB +/-0.5ns remains unproven.',
        'next_action': 'In an isolated constraint-only clone, load a corrected source-consistent clock/clock-group contract before timing analysis, require all27 endpoints in both corners, then select a physical phase/hold fix only if actual violations require it. Do not alter frozen RC2 or manufacture false-path/multicycle exemptions.',
        'board': 'NOT_RUN', 'bitstream': 'NOT_GENERATED'})
    print('HDMI_PHASE_BLOCKED_NONINVERTING_RTL_VS_INVERT_CONSTRAINT; ACTUAL_PATH_COVERAGE_FAIL; ORIGINALS_UNCHANGED')


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage', choices=['prepare', 'query', 'prepare_sta', 'prepare_actual', 'prepare_report', 'prepare_commands', 'prepare_related', 'commands', 'sta', 'sta_actual', 'sta_report', 'sta_related', 'collect'])
    a = p.parse_args()
    if a.stage == 'prepare':
        prepare()
    elif a.stage == 'prepare_sta':
        prepare_sta()
    elif a.stage == 'prepare_actual':
        prepare_actual()
    elif a.stage == 'prepare_report':
        prepare_report()
    elif a.stage == 'prepare_commands':
        prepare_commands()
    elif a.stage == 'prepare_related':
        prepare_related()
    elif a.stage == 'collect':
        collect()
    else:
        run(a.stage)
