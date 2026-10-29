"""Join actual placed macro sites, congestion windows and mapped fanout evidence."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import re

from run_c10_boot_placement import sha


def owner(name):
    for key in ('shared/compute', 'runtime', 'prefix01', 'upper_sppf_storage',
                'feature_storage', 'mirror_storage', 'retirement_storage',
                'u_boot_sram', 'u_l2_unified', 'u_cpu/core', 'u_ethernet_video_link', 'u_dma'):
        if key in name:
            return key
    return '/'.join(name.split('/')[:3])


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--placement-dir', type=Path, required=True)
    ap.add_argument('--synth-dir', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    args = ap.parse_args()
    exports = args.placement_dir / 'readonly_inspection'
    macros = []
    files = list(exports.glob('placed_*.pcf'))
    for path in files:
        for name, kind, x, y, half in re.findall(
                r'def_inst_site \{([^}]+)\} (APM|DRM)_(\d+)_(\d+) (\S+)', path.read_text()):
            macros.append({'instance': name, 'kind': kind, 'x': int(x), 'y': int(y),
                           'subsite': half, 'owner': owner(name),
                           'drm_equivalent': 0.5 if '18k' in name else 1 if kind == 'DRM' else 0})
    counts = Counter(row['kind'] for row in macros)
    source_result = json.loads((args.synth_dir / 'RESULT.json').read_text(encoding='utf-8-sig'))
    exported_drm = sum(row['drm_equivalent'] for row in macros)
    missing = {'apm': source_result['resources']['apm'] - counts['APM'],
               'drm': source_result['resources']['drm'] - exported_drm}
    if any(value < 0 for value in missing.values()):
        raise RuntimeError('export contains more macros than the qualified netlist')
    groups = defaultdict(list)
    for row in macros:
        groups[row['owner']].append(row)
    summary = {key: {'apm': sum(row['kind'] == 'APM' for row in rows),
                     'drm': sum(row['drm_equivalent'] for row in rows),
                     'bounds_site_coordinates': [min(row['x'] for row in rows), min(row['y'] for row in rows),
                                                 max(row['x'] for row in rows), max(row['y'] for row in rows)]}
               for key, rows in groups.items()}
    congestion = args.synth_dir / 'prj_tasks/pnr_1/place_route/place.cgs'
    raw = json.loads(congestion.read_text())
    headings = raw[0]['name']
    windows = []
    for row in raw[1:]:
        values = dict(zip(headings, row['display']))
        percent = float(values['Congestion'].rstrip('%'))
        if percent <= 200:
            continue
        region = row['region']
        local = [m for m in macros if any(x1 <= m['x'] <= x2 and y1 <= m['y'] <= y2 for x1, y1, x2, y2 in region)]
        windows.append({'window': values['Window'], 'direction': values['Direction'],
                        'congestion_percent': percent, 'region_site_coordinates': region,
                        'reported_cell_contributions': row['cell_name'],
                        'macro_count_by_owner_kind': dict(Counter(m['owner'] + '/' + m['kind'] for m in local)),
                        'reported_drm_utilization': values['DRM'], 'reported_apm_utilization': values['APM'],
                        'boot_macros_in_window': sum(m['owner'] == 'u_boot_sram' for m in local)})
    windows.sort(key=lambda row: row['congestion_percent'], reverse=True)
    dmr = next((args.synth_dir / 'prj_tasks/pnr_1/device_map').glob('*.dmr'))
    fanout = []
    section = 'OTHER'
    for line in dmr.read_text(errors='replace').splitlines():
        if re.fullmatch(r'[^|]+Signal:', line.strip()):
            section = line.strip().rstrip(':')
        fields = [part.strip() for part in line.split('|')]
        if len(fields) == 4 and re.fullmatch(r'\d+', fields[3]) and not re.fullmatch(r'[\d.]+', fields[2]):
            fanout.append({'net': fields[1], 'driver': fields[2], 'fanout': int(fields[3]), 'reported_section': section})
    fanout.sort(key=lambda row: row['fanout'], reverse=True)
    result = {'scope': 'ACTUAL_PLACED_MACROS_AND_ESTIMATED_CONGESTION_NOT_ROUTED_STA',
              'input_sha256': {str(p): sha(p) for p in files + [congestion, dmr]},
              'macro_count': dict(counts), 'drm_equivalent': sum(row['drm_equivalent'] for row in macros),
              'missing_from_default_macro_export': missing,
              'export_scope': 'Default PDS export includes only group base instances; non-base group members are not assigned invented coordinates. Counts per window are lower bounds until a detail export is available.',
              'macro_groups': summary, 'severe_windows_over_200_percent': windows,
              'top_mapped_fanout': fanout[:30],
              'causality_limit': 'Co-location and high fanout are measured; causal improvement requires the controlled placement comparison. Windows overlap and must not be summed.',
              'selected_experiment': {'single_change': 'plc_decongestion1_to3', 'seed': 5,
                                      'rtl_clock_constraint_changes': False, 'route': 'DISABLED',
                                      'reason': 'Worst window combines compute43percent/runtime28percent/prefix18percent with full local APM/DRM; spread connectivity before changing Boot or compute architecture.'}}
    args.out.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'macro_groups': summary, 'worst_windows': windows[:3], 'top_fanout': fanout[:5]}, indent=2))


if __name__ == '__main__':
    main()
