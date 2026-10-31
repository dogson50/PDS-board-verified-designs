"""One isolated physical HDMI phase repair; frozen RC2 is never overwritten."""
import argparse
import copy
import importlib.util
from pathlib import Path
import re
import shutil
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import rc2
import hdmi_phase
c, rc = rc2.c, rc2.rc
SOURCE = rc2.OUT
OUT = SOURCE.parent / 'rc2_hdmi_centered_r1'
EVIDENCE = c.REPO / 'evidence/C10_RC2_HDMI_CENTERED_20261031'


def configure():
    rc2.OUT, rc2.EVIDENCE = OUT, EVIDENCE
    rc2.configure()


def prepare():
    rc2.configure()
    old = rc.check_locked()
    diagnosis = c.read(c.REPO / 'evidence/C10_RC2_BOARD_READINESS_20261031/HDMI_ACTUAL_EDGE_DIAGNOSIS.json')
    if not diagnosis['status'].startswith('FAIL_ACTUAL_SAME_PHASE_HOLD'):
        raise RuntimeError('no measured phase-repair justification')
    OUT.mkdir(exist_ok=False)
    manifest = copy.deepcopy(old)
    copied = set()
    for group in ['inputs', 'rom_inputs', 'headers', 'firmware']:
        for row in manifest[group]:
            origin = Path(row['path'])
            target = OUT / origin.relative_to(SOURCE)
            target.parent.mkdir(parents=True, exist_ok=True)
            if origin not in copied:
                if origin.suffix in ['.v', '.sv', '.fdc', '.scf', '.vh']:
                    text = rc.rtl_text(origin).replace(SOURCE.as_posix(), OUT.as_posix())
                    if origin.name == 'colorbar2hdmi_ddr_test_125.sv':
                        if text.count('assign pixclk_out = pix_clk;') != 1:
                            raise RuntimeError('unexpected forwarded-clock implementation')
                        text = text.replace('assign pixclk_out = pix_clk;', 'assign pixclk_out = ~pix_clk;')
                    target.write_text(text, encoding='utf-8')
                else:
                    shutil.copy2(origin, target)
                copied.add(origin)
            row.update(path=str(target), sha256=c.sha(target), rc2_origin=str(origin), rc2_sha256=c.sha(origin))
    script = (SOURCE / 'synth.tcl').read_text().replace(SOURCE.as_posix(), OUT.as_posix())
    (OUT / 'synth.tcl').write_text(script, encoding='utf-8')
    manifest.update(protected=dict(old['protected'], **hdmi_phase.protected()),
        baseline_resources=c.read(SOURCE / 'RESULT.json')['resources'],
        synthesis_script_sha256=c.sha(OUT / 'synth.tcl'),
        single_functional_delta='Actual forwarded pixel clock inverted; OSD/data stay on posedge. Numeric IO delay and every other function preserved.',
        qualification_source=str(SOURCE / 'MANIFEST.json'),
        qualification_source_sha256=c.sha(SOURCE / 'MANIFEST.json'))
    c.write(OUT / 'MANIFEST.json', manifest)
    c.write(EVIDENCE / 'MANIFEST.json', manifest)
    configure()
    rc.check_locked()
    rc.persist({'status': 'PREPARED', 'manifest_sha256': c.sha(OUT / 'MANIFEST.json'),
                'stages': {'directed': {}}, 'rc2_preserved': True})
    print('CENTERED_HDMI_SINGLE_DELTA_PREPARED')


def test(engine, negative=False):
    rc2.no_other_heavy()
    rc.check_locked()
    folder = OUT / ('phase_' + engine + ('_negative' if negative else '_r3'))
    folder.mkdir(exist_ok=False)
    spec = importlib.util.spec_from_file_location('video_component_runner', HERE / 'run.py')
    video = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(video)
    sources = []
    for name in ['hdmi_readout.sv', 'vision_detection_osd.sv']:
        target = folder / name
        shutil.copy2(OUT / 'source' / name, target)
        sources.append(target)
    top = (OUT / 'source/colorbar2hdmi_ddr_test_125.sv').read_text(encoding='utf-8')
    assignment = re.search(r'assign pixclk_out = [^;]+;', top).group()
    if negative:
        assignment = assignment.replace('~pix_clk', 'pix_clk')
    tb = (HERE / 'tb_readout_osd.sv').read_text(encoding='utf-8')
    tb = tb.replace('reg nclk=0,pclk=0,rst_n=0;',
        'reg nclk=0,pclk=0,rst_n=0;\n wire pix_clk=pclk;wire pixclk_out;\n ' + assignment + '\n')
    tb = tb.replace('reg hit;', 'reg hit;\n'
        ' realtime last_change=0,last_sample=0;integer sampled=0;reg launched=0;\n'
        ' always @(posedge pclk or negedge rst_n)if(!rst_n)launched<=0;else launched<=1;\n'
        ' always @(rgb or de or hs or vs)begin\n'
        '  if(rst_n&&sampled>0&&$realtime-last_sample<0.220)$fatal(1,"MS7210 hold violation");\n'
        '  last_change=$realtime;\n end\n'
        ' always @(posedge pixclk_out)if(rst_n&&launched)begin\n'
        '  #0.002; if($realtime-last_change<0.879)$fatal(1,"MS7210 setup violation");\n'
        '  if({de,hs,vs,rgb}!=={expected_de,expected_hs,expected_vs,expected_rgb})$fatal(1,"MS7210 sampled pixel mismatch");\n'
        '  last_sample=$realtime;sampled=sampled+1;\n end')
    tb = tb.replace('$display("READOUT_OSD_PASS',
        'if(sampled<1843200)$fatal(1,"forwarded-clock sample coverage");\n  $display("READOUT_OSD_PASS')
    target = folder / 'tb_readout_osd.sv'
    target.write_text(tb, encoding='utf-8')
    sources.append(target)
    try:
        steps = video.run_component(folder, sources, 'tb_readout_osd', engine, 90)
    except RuntimeError:
        log = (folder / 'run.log').read_text(errors='replace') if (folder / 'run.log').exists() else ''
        if not negative or 'MS7210 setup violation' not in log or (folder / 'qualification.done').exists():
            raise
        result = {'status': 'PASS_NEGATIVE_DETECTED_ORIGINAL_SAME_PHASE',
                  'log_sha256': c.sha(folder / 'run.log'), 'expected_failure': 'MS7210 setup violation'}
    else:
        if negative or not (folder / 'qualification.done').exists():
            raise RuntimeError('phase test missing expected final result')
        result = {'status': 'PASS', 'steps': steps,
                  'scope': 'Actual production readout/OSD, two complete720p rasters, physical forwarded-clock expression extracted from candidate top. Sampled pixels and SDR edge setup/hold; ideal RTL delays, not routed STA.'}
        row = c.read(OUT / 'RESULT.json')
        row['stages']['directed'][engine] = result
        rc.persist(row)
    result['source_sha256'] = {str(p): c.sha(p) for p in sources}
    c.write(EVIDENCE / ('PHASE_' + engine.upper() + ('_NEGATIVE' if negative else '') + '.json'), result)
    print(result['status'])


def map_constraints():
    rc2.map_constraints()
    mapped = c.read(EVIDENCE / 'MAP_CONSTRAINTS.json')
    group = next(v for v in mapped['groups'] if v['boundary'] == 'u_video_lease/stable_frame_bundle')
    text = rc.rtl_text(c.read(OUT / 'RESULT.json')['vm']['path'])
    module = re.search(r'(?ms)^module vision_video_lease\b.*?^endmodule', text).group()
    drivers = re.findall(r'GTP_DFF\w*\s*#\([^;]*?\)\s*\\frame_id\[(\d+)\]\s*\((.*?)\);', module, re.S)
    if len(drivers) != 32 or any('.D (last_id[' + bit + '])' not in ports for bit, ports in drivers):
        raise RuntimeError('canonical frame bundle needs fresh mapping diagnosis')
    sources = ['u_video_lease/last_id[' + str(bit) + ']' for bit in range(32)]
    old = '[get_cells {' + ' '.join(group['sources']) + '}]'
    group['sources'] += sources
    new = '[get_cells {' + ' '.join(group['sources']) + '}]'
    for path in [Path(mapped['path']), OUT / 'constraints/video_boundary.fdc']:
        content = path.read_text()
        if content.count(old) != 3:
            raise RuntimeError('canonical bundle shape changed')
        path.write_text(content.replace(old, new))
    group['canonical_merge'] = 'Actual mapped frame_id D pins consume last_id Q, as separately proved in RC2.'
    mapped['sha256'] = c.sha(mapped['path'])
    c.write(EVIDENCE / 'MAP_CONSTRAINTS.json', mapped)
    print('CENTERED_HDMI_MAPPED_CONSTRAINTS_READY')


def phase_mapping():
    rc.check_locked()
    row = c.read(OUT / 'RESULT.json')
    vm = Path(row['vm']['path'])
    text = rc.rtl_text(vm)
    inverter = re.search(r"GTP_LUT1\s*#\(\s*\.INIT\(2'b01\)\)\s+pix_clk_inv\s*\(\s*\.Z\s*\(nt_pixclk_out\),\s*\.I0\s*\(pix_clk\)\);", text)
    output = re.search(r'(?ms)^\s*pixclk_out_obuf\s*\(\s*\.O\s*\(pixclk_out\),\s*\.I\s*\(nt_pixclk_out\)\);', text)
    if not inverter or not output:
        raise RuntimeError('candidate forwarded-clock primitive changed; inspect before implementation')
    board = OUT / 'constraints/board_with_tx_pins.fdc'
    fdc = rc.rtl_text(board)
    clock = next(line for line in fdc.splitlines() if line.startswith('create_generated_clock -name {hdmi_pix_pad}'))
    group = next(line for line in fdc.splitlines() if line.startswith('set_clock_groups -name pix_clk '))
    delays = [line for line in fdc.splitlines() if line.startswith('set_output_delay -clock [get_clocks {hdmi_pix_pad}]')]
    if not clock.endswith('-invert') or '{pix_clk hdmi_pix_pad}' not in group or len(delays) != 2:
        raise RuntimeError('forwarded-clock or output timing contract mismatch')
    if not any('-max 1.379 ' in line for line in delays) or not any('-min -0.720 ' in line for line in delays):
        raise RuntimeError('numeric IO contract changed')
    c.write(EVIDENCE / 'PHASE_MAPPING.json', {
        'status': 'PASS_MAPPED_REAL_INVERSION_CONSTRAINT_MATCH_PENDING_ROUTED_STA',
        'vm': str(vm), 'vm_sha256': c.sha(vm), 'mapped_inverter': inverter.group(),
        'mapped_output': output.group(), 'board_sha256': c.sha(board),
        'generated_clock': clock, 'clock_group': group, 'output_delays': delays,
        'scope': 'Physical inversion confirmed in synthesized primitives; no routed timing or PCB signoff inherited.'})
    print('REAL_INVERSION_AND_CLOCK_CONTRACT_MATCH')


def hdmi_coverage():
    rc.check_locked()
    import timing
    result = c.read(EVIDENCE / 'TIMING.json')
    root = Path(result['database_root'])
    expected = {'%s_out[%d]' % (color, bit) for color in 'rgb' for bit in range(8)} | {'de_out', 'hs_out', 'vs_out'}
    checks, sources = {}, {}
    for corner in ['slow', 'fast']:
        for check in ['setup', 'hold']:
            path = root / ('report_timing_' + corner + '_path_' + check + '.db')
            rows = [row for table in timing.tables(path) for row in table['rows']
                    if row.get('End Point') in expected]
            if len(rows) != 27 or {row['End Point'] for row in rows} != expected:
                raise RuntimeError('final HDMI endpoint census is not27: ' + corner + '/' + check)
            if any(row['Launch Clock'] != 'pix_clk' or row['Capture Clock'] != 'hdmi_pix_pad'
                   or row['Clock Edges'] != 'rise-rise' or row['Exception']
                   or abs(float(row['Requirement']) - 6.734) > .002 for row in rows):
                raise RuntimeError('final HDMI edge/exception mismatch: ' + corner + '/' + check)
            checks[corner + '/' + check] = {
                'distinct_endpoints': 27, 'worst_slack_ns': min(float(row['Slack']) for row in rows),
                'tns_ns': round(sum(min(0, float(row['Slack'])) for row in rows), 3),
                'failing_endpoints': sum(float(row['Slack']) < 0 for row in rows), 'paths': rows}
            sources[str(path)] = c.sha(path)
    passed = not any(row['failing_endpoints'] for row in checks.values())
    c.write(EVIDENCE / 'HDMI_ENDPOINT_COVERAGE.json', {
        'status': 'PASS27X4_REPORTED_BOARD_BUDGET_NOT_PCB_SIGNOFF' if passed else 'FAIL_HDMI_ROUTED_TIMING',
        'checks': checks, 'report_sha256': sources,
        'phase_mapping_sha256': c.sha(EVIDENCE / 'PHASE_MAPPING.json'),
        'scope': 'Actual inverted forwarded pad, rising MS7210 SDR sample, normal clock reference; unchanged1.379/-0.720ns includes unverified +/-0.5ns PCB allowance. No clock_fall diagnostic or HDMI exceptions.'})
    print('HDMI27X4', {key: row['worst_slack_ns'] for key, row in checks.items()})
    if not passed:
        raise RuntimeError('real HDMI routed timing failed')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['prepare', 'modelsim', 'verilator', 'negative', 'synth', 'map', 'phase_mapping', 'hdmi_coverage', 'dev_map', 'place', 'route', 'route_optimize', 'export', 'routed_constraints', 'sta', 'collect_sta'])
    args = parser.parse_args()
    if args.action == 'prepare':
        prepare()
    else:
        configure()
        if args.action in ['modelsim', 'verilator', 'negative']:
            test('modelsim' if args.action == 'negative' else args.action, args.action == 'negative')
        elif args.action == 'synth':
            rc2.no_other_heavy()
            rc.synth()
        elif args.action == 'map':
            map_constraints()
        elif args.action in ['phase_mapping', 'hdmi_coverage']:
            globals()[args.action]()
        elif args.action in ['dev_map', 'place', 'route', 'route_optimize']:
            rc2.no_other_heavy()
            rc.physical(args.action)
        elif args.action == 'export':
            rc2.export_video_physical(repair_format=True)
        elif args.action == 'routed_constraints':
            rc2.routed_video_constraints()
        else:
            rc2.sta(collect_only=args.action == 'collect_sta')
