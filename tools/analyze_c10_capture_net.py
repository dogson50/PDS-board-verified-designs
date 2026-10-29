"""Attribute the single measured mapped compute net to real drivers and loads."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import re

from run_c10_boot_placement import sha, write


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--vm', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--regions', type=Path, help='PDS read-only -reg_net export; packed cells, not individual FF sites')
    args = ap.parse_args()
    lines = []
    inside = False
    with args.vm.open(encoding='utf-8', errors='replace') as stream:
        for line in stream:
            if re.match(r'^module P125AdaptiveCompute\s', line):
                inside = True
            if inside:
                lines.append(line)
                if line.startswith('endmodule'):
                    break
    if not inside:
        raise RuntimeError('mapped compute module not found')
    text = ''.join(lines)
    cells = []
    for kind, name, body in re.findall(
            r'\b(GTP_\w+)\s*(?:/\*.*?\*/\s*)?(?:#\(.*?\)\s*)?(\S+)\s*\((.*?)\);', text, re.S):
        cells.append({'kind': kind, 'name': name,
                      'pins': dict(re.findall(r'\.(\w+)\s*\(([^()]*)\)', body))})
    loads = defaultdict(list)
    drivers = {}
    outputs = {'Q', 'Z', 'Z5', 'P', 'CPO', 'CXO', 'CXBO', 'COUT'}
    for cell in cells:
        for pin, value in cell['pins'].items():
            net = value.strip()
            if pin in outputs:
                drivers[net] = cell
            else:
                loads[net].append({'kind': cell['kind'], 'name': cell['name'], 'pin': pin})
    net = 'N34513'
    if net not in drivers or len(loads[net]) < 20000:
        raise RuntimeError('qualified whole-SoC capture net no longer matches')
    grouped = Counter()
    for load in loads[net]:
        name = load['name'].lstrip('\\')
        match = re.match(r'(shadow(?:Mask)?_[0-3])_', name)
        group = match.group(1) if match else 'other'
        grouped[(group, load['pin'])] += 1
    driver = drivers[net]
    upstream = {pin: drivers.get(value.strip(), {'unresolved_or_port': value.strip()})
                for pin, value in driver['pins'].items() if pin not in outputs}
    record = {'scope': 'ACTUAL_SYNTHESIS_CONNECTIVITY_NOT_CAUSAL_ROUTABILITY_PROOF',
              'status': 'PASS_SINGLE_NET_ATTRIBUTION', 'vm': str(args.vm), 'vm_sha256': sha(args.vm),
              'module': 'P125AdaptiveCompute', 'net': net,
              'driver': driver, 'immediate_input_drivers': upstream,
              'total_load_pins': len(loads[net]), 'pin_kinds': dict(Counter(row['pin'] for row in loads[net])),
              'groups': [{'group': group, 'pin': pin, 'loads': count}
                         for (group, pin), count in grouped.items()],
              'example_loads': loads[net][:12],
              'rtl_origin': '_GEN_11 inverted capture enable, state/shadowValid/defer/retire/outReady decode',
              'interpretation': 'Global snapshot capture across four output quadrants, not a clock or reset. Co-location in congested windows does not prove this net is their sole cause.',
              'local_candidate': 'Documented syn_maxfan128 on original _GEN_11; executable RTL identical; require mapped split before SoC synthesis',
              'route_sta_board': 'PENDING'}
    if args.regions:
        region_text = args.regions.read_text(encoding='utf-8')
        regions = {name: list(map(int, (x1, y1, x2, y2))) for name, x1, x2, y1, y2 in re.findall(
            r'^def_region (\S+) (\d+) (\d+) (\d+) (\d+)', region_text, re.M)}
        assignments = re.findall(r'^def_inst_region \{([^}]+)\} (\S+)', region_text, re.M)
        distribution = defaultdict(Counter)
        for name, region in assignments:
            match = re.search(r'/(shadow(?:Mask)?_[0-3])_', name)
            distribution[region][match.group(1) if match else 'other_packed_cell'] += 1
        record['placed_neighborhood'] = {
            'path': str(args.regions), 'sha256': sha(args.regions),
            'packed_cell_assignments': len(assignments),
            'regions': [{'name': name, 'bounds_x1_y1_x2_y2': bounds,
                         'packed_cells_by_snapshot_group': dict(distribution[name])}
                        for name, bounds in regions.items()],
            'scope': 'Vendor net-neighborhood export expands packed co-residents; these are coarse regions, not exact pin coordinates or timing delays',
        }
    write(args.out, record)
    print(json.dumps({k: record[k] for k in ('status', 'total_load_pins', 'pin_kinds', 'groups')}, indent=2))


if __name__ == '__main__':
    main()
