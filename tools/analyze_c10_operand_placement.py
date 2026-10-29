"""Read-only same-seed Place comparison, including matched operand byte edges."""
from collections import Counter
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import time
import xml.etree.ElementTree as ET

from analyze_c10_interconnect import PREFIX, cells, modules, stats
from run_c10_boot_placement import PDS, REPO, TOP, read, sha, write
from summarize_c10_placement import parse

ROOT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/operand_groups_r1')
BASE = ROOT.parent / 'capture_fanout_r1'
EVIDENCE = REPO / 'evidence/C10_OPERAND_GROUPS_20261029'
ORIGINAL = ROOT.parent / 'boot_read_ports_r1/soc_synth_initialized_r1'


def timing_tables(synth):
    folder = synth / 'design_workspace/pnr_1/place/report_path_timing/report_db'
    summaries, paths, sources = {}, {}, {}
    for corner in ('slow', 'fast'):
        for check in ('setup', 'hold', 'recovery', 'removal'):
            for is_path in (False, True):
                name = f'report_timing_{corner}_{"path_" if is_path else ""}{check}'
                source = folder / (name + '.db')
                if not source.exists():
                    continue
                table = ET.parse(source).getroot().find('table')
                headers = [n.text or '' for n in table.findall('./column_headers/data')]
                rows = [dict(zip(headers, [n.text or '' for n in row.findall('data')]))
                        for row in table.findall('row')]
                sources[str(source)] = {'sha256': sha(source), 'bytes': source.stat().st_size}
                key = corner + '/' + check
                if not is_path:
                    summaries[key] = rows
                else:
                    worst = {}
                    for row in rows:
                        clocks = row['Launch Clock'] + '/' + row['Capture Clock']
                        if clocks not in worst or float(row['Slack']) < float(worst[clocks]['Slack']):
                            worst[clocks] = row
                    paths[key] = worst
    return {'summaries': summaries, 'worst_reported_paths': paths, 'sources': sources}


def report_timing(out):
    target = out / 'placed_timing'
    target.mkdir(exist_ok=False)
    record = {'scope': 'PLACED_COARSE_DELAY_ESTIMATE_NOT_ROUTED_MULTICORNER_STA',
              'settings': 'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew',
              'runs': {}}
    for name, synth in (('parent', BASE / 'soc_synth_initialized'),
                        ('candidate', ROOT / 'soc_synth_initialized')):
        protected = {str(p): sha(p) for p in (synth / 'capacity_soc.pds',
                     synth / f'prj_tasks/pnr_1/place_route/{TOP}_plc.adf')}
        script = target / (name + '.tcl')
        script.write_text('''open_project {%s}
set_option max_threads 8
open_design -action place
report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew
puts "OPERAND_PLACED_TIMING_NO_FLOW_NO_SAVE"
exit
''' % (synth / 'capacity_soc.pds').as_posix())
        started = time.monotonic()
        log = target / (name + '.log')
        with log.open('wb') as stream:
            code = subprocess.run([str(PDS), '-file', str(script)], cwd=target, stdout=stream,
                                  stderr=subprocess.STDOUT, timeout=180).returncode
        if code or 'OPERAND_PLACED_TIMING_NO_FLOW_NO_SAVE' not in log.read_text(errors='replace'):
            raise RuntimeError('placed timing inspection failed; do not rerun flow')
        if any(sha(Path(p)) != digest for p, digest in protected.items()):
            raise RuntimeError('timing inspection changed protected database/project')
        record['runs'][name] = dict(timing_tables(synth), seconds=round(time.monotonic()-started, 3),
                                   protected_hashes_unchanged=protected,
                                   log_sha256=sha(log), script_sha256=sha(script))
        write(EVIDENCE / 'PLACED_TIMING.json', record)


def sites(folder):
    logic, macros = {}, {}
    for path in folder.glob('*.pcf'):
        text = path.read_text(encoding='utf-8')
        for name, x, y in re.findall(r'#?define_attribute \{(?:i:)?([^}]+)\} \{PAP_LOC\} \{CLM\w*_(\d+)_(\d+):[^}]+\}', text):
            name = re.sub(r'/(?:opit_.*|gateop(?:_\d+)?)$', '', name)
            logic.setdefault(name, set()).add((int(x), int(y)))
        for name, kind, x, y, slot in re.findall(
                r'def_inst_site \{([^}]+)\} (APM|DRM)_(\d+)_(\d+) (\S+)', text):
            macros[name] = {'kind': kind, 'xy': (int(x), int(y)), 'slot': slot}
    return logic, macros


def inside(point, regions):
    return any(a <= point[0] <= c and b <= point[1] <= d for a, b, c, d in regions)


def physical_population(folder, vm):
    logic, macros = sites(folder)
    mapped = cells(modules(vm, ['P125AdaptiveCompute'])['P125AdaptiveCompute'])
    flops = [c for c in mapped if c['kind'].startswith('GTP_DFF')]
    groups = [c for c in flops if re.match(r'localB_\d', c['instance']) and '_rg' in c['instance']]
    located = {c['instance']: sorted(logic[PREFIX + c['instance']]) for c in flops
               if PREFIX + c['instance'] in logic}
    group_sites = {c['instance']: located[c['instance']] for c in groups if c['instance'] in located}
    grouped_inputs = Counter(c['pins'].get('D') for c in groups)
    return logic, macros, located, group_sites, {
        'all_compute_ff': len(flops), 'located_compute_ff': len(located),
        'new_group_ff': len(groups), 'located_new_group_ff': len(group_sites),
        'new_group_input_net_count': len(grouped_inputs),
        'max_new_group_D_loads_per_input_net': max(grouped_inputs.values(), default=0),
        'macro_instances': dict(Counter(m['kind'] for m in macros.values())),
        'occupied_macro_coordinates': {kind: len({m['xy'] for m in macros.values() if m['kind'] == kind})
                                       for kind in ('DRM', 'APM')},
        'scope': 'Compute FF locations only; macro instances and occupied x/y sites are distinct quantities'}


def congestion_rows(path):
    raw = json.loads(path.read_text(encoding='utf-8'))
    return [{'values': dict(zip(raw[0]['name'], r['display'])),
             'region': r['region'], 'cells': r['cell_name']} for r in raw[1:]]


def categories(rows):
    result = {}
    for key in sorted({(r['values']['Type'], r['values']['Direction']) for r in rows}):
        values = [float(r['values']['Congestion'].rstrip('%')) for r in rows
                  if (r['values']['Type'], r['values']['Direction']) == key]
        result['/'.join(key)] = {'reported_windows': len(values), 'worst_percent': max(values),
                                'over_100': sum(v > 100 for v in values),
                                'over_200': sum(v > 200 for v in values)}
    return result


def place_accounting(synth):
    log = (synth / 'prj_tasks/pnr_1/place_route/run_place.log').read_text(errors='replace')
    metrics = {}
    for kind in ('FF', 'LUT as Logic', 'LUT as Bypass', 'LUT as Memory', 'LUT as Distributed RAM'):
        metrics[kind] = sum(map(int, re.findall(r'\|\s*\+\s*' + re.escape(kind) + r'\s*\|\s*(\d+)', log)))
    for kind in ('CLMA', 'CLMS', r'APM\(grid\)', r'DRM\(grid\)'):
        row = re.search(r'\|\s*' + kind + r'\s*\|\s*(\d+)\s*\|\s*(\d+)', log)
        if row:
            metrics[kind.replace('\\', '')] = {'used': int(row[1]), 'available': int(row[2])}
    return metrics


def same_conditions():
    folders = (BASE, ROOT)
    scripts = [(p / 'placement_r1/place.tcl').read_text(encoding='utf-8') for p in folders]
    settings = [[line for line in script.splitlines() if line.startswith('set_option')
                 and 'input_db_file' not in line] for script in scripts]
    inputs = [read(p / 'soc_synth_initialized/RESULT.json')['inputs'] for p in folders]
    constraints = [{r['path']: r['sha256'] for r in rows if Path(r['path']).suffix.lower() == '.fdc'}
                   for rows in inputs]
    if settings[0] != settings[1] or not constraints[0] or constraints[0] != constraints[1]:
        raise RuntimeError('paired placement settings/constraint mismatch')
    return {'identical_place_options': settings[0], 'identical_constraint_hashes': constraints[0],
            'script_sha256': {str(p / 'placement_r1/place.tcl'): sha(p / 'placement_r1/place.tcl') for p in folders}}


def overlap(left, right):
    def area(rect):
        x, y, u, v = rect
        return (u-x+1) * (v-y+1)
    intersection = sum(max(0, min(c, g)-max(a, e)+1) * max(0, min(d, h)-max(b, f)+1)
                       for a,b,c,d in left for e,f,g,h in right)
    return intersection / (sum(map(area, left)) + sum(map(area, right)) - intersection)


def region_population(regions, population):
    logic, macros, flops, groups, _ = population
    local_macros = {n: m for n, m in macros.items() if inside(m['xy'], regions)}
    return {'macros': local_macros,
            'macro_instances': dict(Counter(m['kind'] for m in local_macros.values())),
            'occupied_macro_coordinates': {kind: len({m['xy'] for m in local_macros.values() if m['kind'] == kind})
                                           for kind in ('DRM', 'APM')},
            'located_compute_ff': sum(any(inside(p, regions) for p in points) for points in flops.values()),
            'new_group_ff': sum(any(inside(p, regions) for p in points) for points in groups.values()),
            'selected_export_logic_instances': sum(any(inside(p, regions) for p in points) for points in logic.values())}


def geometry(folder, vm):
    logic, apms = {}, {}
    paths = list(folder.glob('*.pcf'))
    for path in paths:
        text = path.read_text(encoding='utf-8')
        for name, x, y in re.findall(r'#?define_attribute \{(?:i:)?([^}]+)\} \{PAP_LOC\} \{CLM\w*_(\d+)_(\d+):[^}]+\}', text):
            logical = re.sub(r'/(?:opit_.*|gateop(?:_\d+)?)$', '', name)
            logical = re.sub(r'_copy(?:_\d+)?(?=\[\d+\]$)', '', logical)
            logic.setdefault(logical, []).append((int(x), int(y)))
        for name, x, y in re.findall(r'def_inst_site \{([^}]+)\} APM_(\d+)_(\d+)', text):
            apms[name] = (int(x), int(y))
    text = modules(vm, ['P125AdaptiveCompute'])['P125AdaptiveCompute']
    pairs = re.findall(r'\bbbl_mac2_s8_exact\w*\s+(pair(?:_\d+)?)\s*\((.*?)\);', text, re.S)
    edges = {}
    for name, body in pairs:
        site = apms.get(PREFIX + name + '/u_low/u_apm/gopapm')
        if site is None:
            continue
        for port, net in re.findall(r'\.(a0|b0|b1)\s*\(([^()]*)\)', body):
            # A packed alias can omit bit locations. Keep observed coverage explicit.
            points = [xy for bit in range(8) for xy in logic.get(PREFIX + net.strip() + '[%d]' % bit, [])]
            if points:
                edges[(name, port)] = max(abs(x-site[0])+abs(y-site[1]) for x, y in points)
    return edges, {'expected_edges': len(pairs)*3, 'located_edges': len(edges),
                   'inputs': {str(p): sha(p) for p in paths + [vm]}}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--reuse-export', action='store_true', help='Analyze existing read-only PCF without invoking PDS')
    ap.add_argument('--report-timing', action='store_true', help='One read-only paired placed timing report; no flow')
    args = ap.parse_args()
    synth = ROOT / 'soc_synth_initialized'
    result = read(ROOT / 'placement_r1/RESULT.json')
    if result['status'] != 'PASS_PLACE_ONLY':
        raise RuntimeError('completed Place required')
    out = ROOT / 'physical_review'
    out.mkdir(exist_ok=args.reuse_export)
    project = synth / 'capacity_soc.pds'
    placed = synth / f'prj_tasks/pnr_1/place_route/{TOP}_plc.adf'
    protected = {str(p): sha(p) for p in (project, placed)}
    script = out / 'export.tcl'
    export_script = '''open_project {%s}
set_option max_threads 8
open_design -action place
generate_constraint -file {%s} -dev_unit APM -detail
generate_constraint -file {%s} -dev_unit DRM -detail
generate_constraint -file {%s} -logic -detail -module_inst g_npu.u_npu_endpoint/engine/shared/compute
generate_constraint -file {%s} -logic -detail -module_inst u_dma
generate_constraint -file {%s} -logic -detail -module_inst g_npu.u_npu_endpoint/engine/chain_writer
puts "OPERAND_READONLY_EXPORT_NO_FLOW_NO_SAVE"
exit
''' % (project.as_posix(), *[(out / name).as_posix() for name in
       ('placed_APM.pcf', 'placed_DRM.pcf', 'compute.pcf', 'dma.pcf', 'chain_writer.pcf')])
    code = 0
    if not args.reuse_export:
        script.write_text(export_script)
        with (out / 'export.log').open('wb') as stream:
            code = subprocess.run([str(PDS), '-file', str(script)], cwd=out, stdout=stream,
                                  stderr=subprocess.STDOUT, timeout=180).returncode
    if code or len(list(out.glob('*.pcf'))) != 5 or 'OPERAND_READONLY_EXPORT_NO_FLOW_NO_SAVE' not in (out / 'export.log').read_text(errors='replace'):
        raise RuntimeError('read-only export failed; retain first failure')
    if any(sha(Path(p)) != digest for p, digest in protected.items()):
        raise RuntimeError('read-only inspection changed protected input')
    if sha(placed) != result['placed_adf']['sha256']:
        raise RuntimeError('placed ADF differs from completed placement result')
    if args.report_timing:
        report_timing(out)
    baseline, candidate = [parse(p / 'prj_tasks/pnr_1/place_route/place.cgs')
                           for p in (BASE / 'soc_synth_initialized', synth)]
    original = parse(ORIGINAL / 'prj_tasks/pnr_1/place_route/place.cgs')
    old_edges, old_sources = geometry(BASE / 'read_only_physical_exports',
        BASE / f'soc_synth_initialized/prj_tasks/syn_1/synthesize/{TOP}_syn.vm')
    new_edges, new_sources = geometry(out, synth / f'prj_tasks/syn_1/synthesize/{TOP}_syn.vm')
    common = old_edges.keys() & new_edges.keys()
    common_stats = {port: {'edges': sum(pin == port for _, pin in common),
                          'baseline': stats([old_edges[k] for k in common if k[1] == port]),
                          'candidate': stats([new_edges[k] for k in common if k[1] == port])}
                    for port in ('a0', 'b0', 'b1')}
    old_pop = physical_population(BASE / 'read_only_physical_exports',
        BASE / f'soc_synth_initialized/prj_tasks/syn_1/synthesize/{TOP}_syn.vm')
    new_pop = physical_population(out, synth / f'prj_tasks/syn_1/synthesize/{TOP}_syn.vm')
    old_rows, new_rows = [congestion_rows(p / 'prj_tasks/pnr_1/place_route/place.cgs')
                          for p in (BASE / 'soc_synth_initialized', synth)]
    anchors = [r for r in old_rows if r['values']['Window'] in ('window1', 'window11', 'window27')]
    anchors += sorted(new_rows, key=lambda r: float(r['values']['Congestion'].rstrip('%')), reverse=True)[:3]
    fixed_regions = []
    for i, anchor in enumerate(anchors):
        matches = [r for r in (new_rows if i < 3 else old_rows)
                   if r['values']['Direction'] == anchor['values']['Direction']
                   and r['values']['Type'] == anchor['values']['Type']]
        matches.sort(key=lambda r: overlap(anchor['region'], r['region']), reverse=True)
        fixed_regions.append({'anchor_design': 'parent' if i < 3 else 'candidate',
            'anchor_report': anchor,
            'same_direction_overlapping_reports': [dict(r, region_iou=overlap(anchor['region'], r['region']))
                                                   for r in matches[:3] if overlap(anchor['region'], r['region']) > 0],
            'parent_at_exact_anchor': region_population(anchor['region'], old_pop),
            'candidate_at_exact_anchor': region_population(anchor['region'], new_pop)})
    delta = {k: candidate['placement_metrics']['final_ep_fp'][k] - baseline['placement_metrics']['final_ep_fp'][k]
             for k in ('wire_length_raw', 'wns_raw', 'tns_raw')}
    rejected = (candidate['worst_windows'][0]['congestion_percent'] > baseline['worst_windows'][0]['congestion_percent']
                and delta['wire_length_raw'] > 0)
    record = {'scope': 'SAME_SEED_PLACE_AND_GEOMETRIC_BYTE_EDGES_NOT_ROUTED_LENGTH_OR_STA',
              'original_initialized_baseline': original, 'baseline': baseline, 'candidate': candidate,
              'place_result': result,
              'same_conditions': same_conditions(),
              'physical_place_accounting': {'parent': place_accounting(BASE / 'soc_synth_initialized'),
                                            'candidate': place_accounting(synth)},
              'congestion_categories': {'parent': categories(old_rows), 'candidate': categories(new_rows)},
              'place_cost_delta': delta,
              'physical_population': {'parent': old_pop[-1], 'candidate': new_pop[-1]},
              'fixed_coordinate_regions': fixed_regions,
              'matched_operand_edges': common_stats,
              'baseline_geometry': old_sources, 'candidate_geometry': new_sources,
              'protected_hashes_unchanged': protected, 'route_authorized': False,
              'decision': 'REJECT_GLOBAL_CONGESTION_AND_WIRE_LENGTH_REGRESSION' if rejected
                          else 'PENDING_ENGINEER_REVIEW_NO_AUTOMATIC_ROUTE',
              'candidate_selected': False if rejected else None,
              'selected_reference': str(BASE / 'soc_synth_initialized') if rejected else None,
              'limitations': ['Byte-edge distance uses surviving FF aliases; compare only identical pair/port intersection.',
                             'Geometry is not routed length or an identification of blocked router nets.',
                             'Replicated sampling-input, clock and CE pressure is assessed by global Place, not this byte-edge subset.',
                             'CGS is a reported hotspot list, not a uniform grid: window IDs and overlapping window counts are not interchangeable area measurements.',
                             'Local CGS density fields apply only to each report rectangle. Exact fixed-region macro/compute FF populations come from PCF.',
                             'Placed coarse-delay paths, when requested, are separate in PLACED_TIMING.json; neither they nor raw placer WNS/TNS qualify as routed STA.']}
    write(EVIDENCE / 'PLACEMENT_COMPARISON.json', record)
    for source, name in ((ROOT / 'placement_r1/RESULT.json', 'PLACEMENT_RESULT.json'),
                         (synth / 'prj_tasks/pnr_1/place_route/place.cgs', 'place.cgs'),
                         (synth / 'prj_tasks/pnr_1/place_route/run_place.log', 'run_place.log')):
        shutil.copy2(source, EVIDENCE / name)
    artifacts = [ROOT / 'placement_r1/RESULT.json', ROOT / 'placement_r1/place.tcl',
                 ROOT / 'placement_r1/dev_map.tcl', project, placed,
                 synth / f'prj_tasks/syn_1/synthesize/{TOP}_syn.adf',
                 synth / f'prj_tasks/syn_1/synthesize/{TOP}_syn.vm']
    for directory in (synth / 'prj_tasks/pnr_1/place_route', synth / 'prj_tasks/pnr_1/device_map'):
        artifacts.extend(p for p in directory.iterdir() if p.is_file())
    artifacts.extend(p for p in out.rglob('*') if p.is_file())
    write(EVIDENCE / 'PLACEMENT_ARTIFACT_INDEX.json', {
        'scope': 'PROTECTED_EXTERNAL_PHYSICAL_DATABASES_AND_READONLY_EXPORTS',
        'source_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO, text=True).strip(),
        'artifacts': [{'path': str(p), 'sha256': sha(p), 'bytes': p.stat().st_size}
                      for p in sorted(set(artifacts)) if p.exists()],
        'reproduction_analysis_only': 'py -3 tools/analyze_c10_operand_placement.py --reuse-export',
        'eda_rerun': 'NOT_AUTHORIZED_NO_SEED_SWEEP_NO_ROUTE',
        'analysis_recovery': 'First post-export analysis failed on rectangle variable shadowing; corrected parser and reused the five PCFs. No export, synthesis, Place or Full74 rerun.'})
    print(json.dumps({'baseline_worst': baseline['worst_windows'][0]['congestion_percent'],
                      'candidate_worst': candidate['worst_windows'][0]['congestion_percent'],
                      'windows_over_100': [baseline['windows_over_100_percent'], candidate['windows_over_100_percent']],
                      'matched_operand_edges': common_stats}))


if __name__ == '__main__':
    main()
