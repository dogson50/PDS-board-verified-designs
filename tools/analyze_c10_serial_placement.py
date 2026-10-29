"""One read-only physical review of serial retirement against frozen fanout128."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import time

from analyze_c10_interconnect import stats
from analyze_c10_operand_placement import (
    categories, congestion_rows, geometry, overlap, physical_population,
    place_accounting, region_population, timing_tables,
)
from run_c10_boot_placement import PDS, REPO, TOP, read, sha, write
from summarize_c10_placement import parse

ROOT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/serial_retire_r1')
BASE = ROOT.parent / 'capture_fanout_r1'
EVIDENCE = REPO / 'evidence/C10_SERIAL_RETIRE_20261029'


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--reuse-export', action='store_true')
    args = ap.parse_args()
    synth = ROOT / 'soc_synth_initialized'
    placed_result = read(ROOT / 'placement_r1/RESULT.json')
    if placed_result['status'] != 'PASS_PLACE_ONLY':
        raise RuntimeError('completed, same-source Place required')
    project = synth / 'capacity_soc.pds'
    placed = synth / f'prj_tasks/pnr_1/place_route/{TOP}_plc.adf'
    protected = {str(p): sha(p) for p in (project, placed)}
    if sha(placed) != placed_result['placed_adf']['sha256']:
        raise RuntimeError('placed database identity changed')
    settings = []
    constraints = []
    for root in (BASE, ROOT):
        script = (root / 'placement_r1/place.tcl').read_text(encoding='utf-8')
        settings.append([line for line in script.splitlines()
                         if line.startswith('set_option') and 'input_db_file' not in line])
        constraints.append({r['path']: r['sha256']
                            for r in read(root / 'soc_synth_initialized/RESULT.json')['inputs']
                            if r['kind'] == 'constraint'})
    if settings[0] != settings[1] or not constraints[0] or constraints[0] != constraints[1]:
        raise RuntimeError('Place options or constraints differ')
    out = ROOT / 'physical_review'
    out.mkdir(exist_ok=args.reuse_export)
    if not args.reuse_export:
        exports = [('placed_APM.pcf', '-dev_unit APM -detail'),
                   ('placed_DRM.pcf', '-dev_unit DRM -detail'),
                   ('compute.pcf', '-logic -detail -module_inst g_npu.u_npu_endpoint/engine/shared/compute'),
                   ('dma.pcf', '-logic -detail -module_inst u_dma'),
                   ('chain_writer.pcf', '-logic -detail -module_inst g_npu.u_npu_endpoint/engine/chain_writer')]
        commands = '\n'.join('generate_constraint -file {%s} %s' % ((out / name).as_posix(), flags)
                             for name, flags in exports)
        script = out / 'export.tcl'
        script.write_text('''open_project {%s}
set_option max_threads 8
open_design -action place
%s
report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew
puts "SERIAL_READONLY_EXPORT_NO_FLOW_NO_SAVE"
exit
''' % (project.as_posix(), commands))
        start = time.monotonic()
        with (out / 'export.log').open('wb') as stream:
            code = subprocess.run([str(PDS), '-file', str(script)], cwd=out,
                                  stdout=stream, stderr=subprocess.STDOUT, timeout=240).returncode
        write(out / 'EXPORT.json', {'exit_code': code, 'seconds': round(time.monotonic()-start, 3),
                                   'script_sha256': sha(script), 'log_sha256': sha(out / 'export.log')})
    if (read(out / 'EXPORT.json')['exit_code'] or len(list(out.glob('*.pcf'))) != 5
            or 'SERIAL_READONLY_EXPORT_NO_FLOW_NO_SAVE' not in (out / 'export.log').read_text(errors='replace')):
        raise RuntimeError('read-only export incomplete; keep evidence without rerunning flow')
    if any(sha(Path(p)) != digest for p, digest in protected.items()):
        raise RuntimeError('read-only query changed protected project/database')
    old_synth = BASE / 'soc_synth_initialized'
    old_exports = BASE / 'read_only_physical_exports'
    old_vm = old_synth / f'prj_tasks/syn_1/synthesize/{TOP}_syn.vm'
    new_vm = synth / f'prj_tasks/syn_1/synthesize/{TOP}_syn.vm'
    baseline, candidate = [parse(p / 'prj_tasks/pnr_1/place_route/place.cgs') for p in (old_synth, synth)]
    old_pop, new_pop = physical_population(old_exports, old_vm), physical_population(out, new_vm)
    old_rows, new_rows = [congestion_rows(p / 'prj_tasks/pnr_1/place_route/place.cgs') for p in (old_synth, synth)]
    old_edges, old_sources = geometry(old_exports, old_vm)
    new_edges, new_sources = geometry(out, new_vm)
    common = old_edges.keys() & new_edges.keys()
    geometry_comparison = {pin: {'edges': sum(port == pin for _, port in common),
                                'baseline': stats([old_edges[k] for k in common if k[1] == pin]),
                                'candidate': stats([new_edges[k] for k in common if k[1] == pin])}
                           for pin in ('a0', 'b0', 'b1')}
    anchors = [('baseline', r) for r in old_rows if r['values']['Window'] in ('window1', 'window11', 'window27')]
    anchors += [('candidate', r) for r in sorted(new_rows, key=lambda r: float(r['values']['Congestion'].rstrip('%')), reverse=True)[:5]]
    fixed = []
    for design, anchor in anchors:
        matches = [r for r in (new_rows if design == 'baseline' else old_rows)
                   if all(r['values'][k] == anchor['values'][k] for k in ('Type', 'Direction'))]
        matches.sort(key=lambda r: overlap(anchor['region'], r['region']), reverse=True)
        fixed.append({'anchor_design': design, 'anchor': anchor,
                      'same_type_direction_overlapping_reports': [dict(r, region_iou=overlap(anchor['region'], r['region']))
                                                                 for r in matches[:3] if overlap(anchor['region'], r['region']) > 0],
                      'baseline_exact_region': region_population(anchor['region'], old_pop),
                      'candidate_exact_region': region_population(anchor['region'], new_pop)})
    reduction = 100 * (1-candidate['worst_windows'][0]['congestion_percent']/baseline['worst_windows'][0]['congestion_percent'])
    wire = [p['placement_metrics']['final_ep_fp']['wire_length_raw'] for p in (baseline, candidate)]
    gain = (reduction >= 20 and wire[1] <= wire[0]*1.03
            and candidate['windows_over_100_percent'] <= baseline['windows_over_100_percent']*1.05
            and len(candidate['windows_over_200_percent']) <= len(baseline['windows_over_200_percent']))
    record = {'scope': 'SAME_SEED_PLACEMENT_AND_GEOMETRIC_ESTIMATES_NOT_ROUTED_STA',
              'baseline': baseline, 'candidate': candidate, 'worst_reduction_percent': round(reduction, 4),
              'wirelength_change_percent': round(100*(wire[1]/wire[0]-1), 4),
              'same_place_options': settings[0], 'same_constraints': constraints[0],
              'physical_place_accounting': {'baseline': place_accounting(old_synth), 'candidate': place_accounting(synth)},
              'congestion_categories': {'baseline': categories(old_rows), 'candidate': categories(new_rows)},
              'compute_ff_and_macro_coverage': {'baseline': old_pop[-1], 'candidate': new_pop[-1]},
              'fixed_coordinate_regions': fixed, 'matched_operand_geometry': geometry_comparison,
              'geometry_sources': {'baseline': old_sources, 'candidate': new_sources},
              'physical_screen_gain': gain,
              'decision': 'REVIEW_PLACED_TIMING_BEFORE_SINGLE_BOUNDED_ROUTE' if gain else 'REJECT_NO_SYSTEMIC_PHYSICAL_GAIN_NO_ROUTE',
              'limitations': ['CGS windows overlap and are not uniform grids; do not sum area or equate IDs.',
                              'Geometric Manhattan distance is not routed length or proof of a blocked net.',
                              'Place raw WNS/TNS and coarse estimated paths are not routed multicorner STA.'],
              'protected_project_and_adf_unchanged': protected}
    write(EVIDENCE / 'PLACEMENT_COMPARISON.json', record)
    parent_timing = read(REPO / 'evidence/C10_OPERAND_GROUPS_20261029/PLACED_TIMING.json')['runs']['parent']
    write(EVIDENCE / 'PLACED_TIMING.json', {'scope': 'PLACED_COARSE_DELAY_ESTIMATE_NOT_ROUTED_MULTICORNER_STA',
                                          'baseline': parent_timing, 'candidate': timing_tables(synth),
                                          'baseline_reused_not_rerun': True})
    for source in (ROOT / 'placement_r1/RESULT.json', synth / 'prj_tasks/pnr_1/place_route/place.cgs',
                   synth / 'prj_tasks/pnr_1/place_route/run_place.log'):
        shutil.copy2(source, EVIDENCE / ('PLACEMENT_RESULT.json' if source.name == 'RESULT.json' else source.name))
    paths = [Path(p) for p in protected] + [p for p in out.iterdir() if p.is_file()]
    for folder in (synth / 'prj_tasks/pnr_1/place_route', synth / 'prj_tasks/pnr_1/device_map'):
        paths += [p for p in folder.iterdir() if p.is_file()]
    write(EVIDENCE / 'PLACEMENT_ARTIFACT_INDEX.json', {'source_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO, text=True).strip(),
          'artifacts': [{'path': str(p), 'sha256': sha(p), 'bytes': p.stat().st_size} for p in sorted(set(paths))],
          'reproduce_analysis_only': 'py tools/analyze_c10_serial_placement.py --reuse-export'})
    print(json.dumps({key: record[key] for key in ('decision', 'worst_reduction_percent', 'wirelength_change_percent', 'physical_screen_gain')}))


if __name__ == '__main__':
    main()
