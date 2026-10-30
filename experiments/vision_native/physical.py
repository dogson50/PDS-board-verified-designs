"""One read-only physical export and same-condition whole-SoC decision."""
from collections import Counter
import argparse
import importlib.util
from pathlib import Path
import re

spec = importlib.util.spec_from_file_location('soc', Path(__file__).with_name('soc.py'))
s = importlib.util.module_from_spec(spec)
spec.loader.exec_module(s)
n = s.n
from summarize_c10_placement import parse
from analyze_c10_operand_placement import sites, inside, categories, congestion_rows, place_accounting, timing_tables


def region(pop, rectangles):
    logic, macros = pop
    selected = {name: item for name, item in macros.items() if inside(item['xy'], rectangles)}
    return {'macro_instances': dict(Counter(m['kind'] for m in selected.values())),
        'macro_sites': {kind: len({m['xy'] for m in selected.values() if m['kind'] == kind}) for kind in ['APM', 'DRM']},
        'selected_compute_logic_instances': sum(any(inside(xy, rectangles) for xy in points) for points in logic.values()),
        'macro_names': sorted(selected)}


def main(reuse_export=False):
    place = n.read(n.EVIDENCE / 'PLACEMENT.json')
    if place['status'] != 'PASS_PLACE_ONLY':
        raise RuntimeError('Place not complete')
    before = n.read(s.BASE / 'RESULT.json')
    after = n.read(n.EVIDENCE / 'SOC_SYNTHESIS.json')
    constraints = [{r['path']: r['sha256'] for r in result['inputs'] if r['kind'] == 'constraint'} for result in [before, after]]
    scripts = [(root / 'place.tcl').read_text() for root in [s.BASE.parent / 'placement_r1', n.OUT / 'placement_r1']]
    settings = [[line for line in text.splitlines() if line.startswith('set_option') and 'input_db_file' not in line] for text in scripts]
    if settings[0] != settings[1] or not constraints[0] or constraints[0] != constraints[1]:
        raise RuntimeError('physical comparison conditions differ')
    out = n.OUT / 'physical_review'
    if not reuse_export:
        out.mkdir(exist_ok=False)
    project = s.OUT / 'capacity_soc.pds'
    adf = s.OUT / ('prj_tasks/pnr_1/place_route/' + s.TOP + '_plc.adf')
    protected = {str(p): n.sha(p) for p in [project, adf, Path(after['adf']['path'])]}
    if reuse_export:
        if protected != n.read(out / 'PROTECTED.json'):
            raise RuntimeError('physical inputs differ from completed export')
    else:
        n.write(out / 'PROTECTED.json', protected)
    script = out / 'export.tcl'
    tcl = ('open_project {' + project.as_posix() + '}\nset_option max_threads 8\nopen_design -action place\n' +
        '\n'.join('generate_constraint -file {' + (out / name).as_posix() + '} ' + options for name, options in [
            ('placed_APM.pcf', '-dev_unit APM -detail'), ('placed_DRM.pcf', '-dev_unit DRM -detail'),
            ('tile.pcf', '-logic -detail -module_inst g_npu.u_npu_endpoint/kernel/tile')]) +
        '\nreport_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\nputs "NATIVE_PHYSICAL_READONLY_COMPLETE_NO_SAVE_NO_FLOW"\nexit\n')
    if reuse_export:
        if script.read_text() != tcl:
            raise RuntimeError('completed export script differs')
        run = {'status': 'REUSED_COMPLETED_READONLY_EXPORT_NO_EDA', 'log_sha256': n.sha(out / 'export.log')}
    else:
        script.write_text(tcl)
        run = n.step(out, 'export', [n.base.PDS, '-file', script], 300)
    if 'NATIVE_PHYSICAL_READONLY_COMPLETE_NO_SAVE_NO_FLOW' not in (out / 'export.log').read_text(errors='replace'):
        raise RuntimeError('read-only export incomplete')
    if any(n.sha(Path(p)) != digest for p, digest in protected.items()):
        raise RuntimeError('protected physical database changed')
    folders = [s.BASE, s.OUT]
    summaries = [parse(p / 'prj_tasks/pnr_1/place_route/place.cgs') for p in folders]
    rows = [congestion_rows(p / 'prj_tasks/pnr_1/place_route/place.cgs') for p in folders]
    old_sites = sites(s.BASE.parent / 'read_only_physical_exports')
    new_sites = sites(out)
    anchors = [('baseline', r) for r in rows[0] if r['values']['Window'] in ['window1', 'window11', 'window27']]
    anchors += [('candidate', r) for r in sorted(rows[1], key=lambda r: float(r['values']['Congestion'].rstrip('%')), reverse=True)[:5]]
    regions = [{'anchor_design': name, 'window': row, 'baseline_same_coordinates': region(old_sites, row['region']),
        'candidate_same_coordinates': region(new_sites, row['region'])} for name, row in anchors]
    wire = [q['placement_metrics']['final_ep_fp']['wire_length_raw'] for q in summaries]
    reduction = 100 * (1 - summaries[1]['worst_windows'][0]['congestion_percent'] / summaries[0]['worst_windows'][0]['congestion_percent'])
    gain = reduction > 0 and wire[1] < wire[0] and summaries[1]['windows_over_100_percent'] < summaries[0]['windows_over_100_percent'] and len(summaries[1]['windows_over_200_percent']) < len(summaries[0]['windows_over_200_percent'])
    populations = {}
    for name, pop in [('baseline', old_sites), ('candidate', new_sites)]:
        macros = pop[1]
        populations[name] = {'macro_instances': dict(Counter(m['kind'] for m in macros.values())),
            'unique_macro_sites': {kind: len({m['xy'] for m in macros.values() if m['kind'] == kind}) for kind in ['APM', 'DRM']},
            'macro_columns': {kind: dict(Counter(str(m['xy'][0]) for m in macros.values() if m['kind'] == kind)) for kind in ['APM', 'DRM']},
            'selected_compute_logic_instances': len(pop[0])}
    timing = timing_tables(s.OUT)
    if not timing['summaries'] or not timing['sources']:
        raise RuntimeError('no real placed timing tables')
    baseline_timing = n.read(n.REPO / 'evidence/C10_OPERAND_GROUPS_20261029/PLACED_TIMING.json')['runs']['parent']
    result = {'scope': 'PLACE_ONLY_NOT_ROUTE_STA_BITSTREAM_BOARD', 'same_place_options': settings[0], 'same_constraints': constraints[0],
        'baseline': summaries[0], 'candidate': summaries[1], 'worst_reduction_percent': reduction,
        'wire_length_change_percent': 100 * (wire[1] / wire[0] - 1),
        'physical_accounting': {name: place_accounting(root) for name, root in zip(['baseline', 'candidate'], folders)},
        'congestion_categories': {name: categories(q) for name, q in zip(['baseline', 'candidate'], rows)},
        'macro_populations': populations, 'same_coordinate_regions': regions,
        'limits': 'CGS windows overlap and are not summed. Logic exports select old Compute vs new Tile; counts are located subsets, not equivalent net-new FF. Macro site count is distinct from mapped primitive count.',
        'area_deltas': after['deltas'], 'global_physical_gain': gain,
        'decision': 'SYSTEMIC_PHYSICAL_GAIN_REQUIRES_TIMING_AND_ROUTE_REVIEW' if gain else 'NO_SYSTEMIC_PHYSICAL_GAIN',
        'decision_rule': 'User requires Pareto judgment. Positive changes in worst/windows/wire are a review trigger, not Route approval or STA qualification; 20% is not an absolute veto.',
        'export': run, 'protected_hashes_unchanged': protected,
        'physical_artifacts': {str(p): {'sha256': n.sha(p), 'bytes': p.stat().st_size} for p in out.glob('*.pcf')}}
    n.write(n.EVIDENCE / 'PLACEMENT_COMPARISON.json', result)
    n.write(n.EVIDENCE / 'PLACED_TIMING.json', {'scope': 'PLACED_COARSE_ESTIMATE_NOT_ROUTED_STA', 'baseline': baseline_timing, 'candidate': timing})
    print({k: result[k] for k in ['decision', 'worst_reduction_percent', 'wire_length_change_percent']})


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reuse-export', action='store_true', help='Recompute evidence from the finished read-only export; no PDS execution')
    main(parser.parse_args().reuse_export)
