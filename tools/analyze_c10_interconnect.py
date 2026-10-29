"""Read-only connectivity and site-distance evidence for the existing placed SoC."""
from collections import Counter, defaultdict
import json
from pathlib import Path
import re
import statistics

from run_c10_boot_placement import sha, write, REPO

BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/soc_synth_initialized')
OUT = REPO / 'evidence/C10_PHYSICAL_ARCHITECTURE_20261029'
PLACED = BASE.parent / 'read_only_physical_exports'
RTL = REPO / 'third_party/p125-npu/rtl/p125_npu_c10_20261028'
PREFIX = 'g_npu.u_npu_endpoint/engine/shared/compute/'


def modules(path, wanted):
    result, current, lines = {}, None, []
    with path.open(encoding='utf-8', errors='strict') as source:
        for line in source:
            match = re.match(r'^module\s+(\S+)', line)
            if match:
                current = match[1] if match[1] in wanted else None
                lines = []
            if current:
                lines.append(line)
                if line.startswith('endmodule'):
                    result[current] = ''.join(lines)
                    current = None
    if set(result) != set(wanted):
        raise RuntimeError('missing requested mapped module')
    return result


def cells(text):
    return [{'kind': kind, 'instance': name.lstrip('\\'),
             'pins': {p: v.strip() for p, v in re.findall(r'\.(\w+)\s*\(([^()]*)\)', body)}}
            for kind, name, body in re.findall(
                r'\b(GTP_\w+)\s*(?:/\*.*?\*/\s*)?(?:#\(.*?\)\s*)?(\S+)\s*\((.*?)\);', text, re.S)]


def stats(values):
    if not values:
        return {'count': 0}
    ordered = sorted(values)
    return {'count': len(values), 'min': min(values), 'median': statistics.median(values),
            'p95': ordered[int((len(values) - 1) * .95)], 'max': max(values)}


def simple_net(value):
    return bool(re.fullmatch(r'(?:[A-Za-z_]\w*|\\\S+\s+)(?:\[\d+\])?', value))


def output_cone(primitive_cells, names, logic, root):
    outputs = {'Q', 'Z', 'Z5', 'Z6', 'P', 'DOA', 'DOB', 'CPO', 'CXO', 'COUT'}
    drivers = {net: cell for cell in primitive_cells for pin, net in cell['pins'].items()
               if pin in outputs}
    reached, leaves, edges = {}, set(), []
    def visit(net, depth=0):
        cell = drivers.get(net)
        if cell is None or cell['kind'].startswith('GTP_DFF'):
            leaves.add(net)
            return depth
        if cell['instance'] in reached:
            return depth
        reached[cell['instance']] = cell
        levels = [depth]
        for pin, source in cell['pins'].items():
            if pin in outputs or not simple_net(source):
                continue
            driver = drivers.get(source)
            if driver:
                a = logic.get(root + driver['instance'], [])
                b = logic.get(root + cell['instance'], [])
                if a and b:
                    edges.append({'net': source, 'driver': driver['instance'], 'sink': cell['instance'],
                                  'driver_sites': a, 'sink_sites': b,
                                  'manhattan_sites': max(abs(x-u)+abs(y-v) for x,y in a for u,v in b)})
            levels.append(visit(source, depth + 1))
        return max(levels)
    depth = max(visit(net) for net in names)
    edges.sort(key=lambda e:e['manhattan_sites'], reverse=True)
    return {'root_bits': len(names), 'unique_primitive_cells': len(reached),
            'kinds': dict(Counter(c['kind'] for c in reached.values())),
            'max_dfs_depth_upper_bound': depth, 'leaves': sorted(leaves),
            'located_cell_count': sum(bool(logic.get(root+n)) for n in reached),
            'located_edges': stats([e['manhattan_sites'] for e in edges]),
            'longest_located_edges': edges[:12]}


def main():
    files = list(PLACED.glob('*.pcf'))
    if len(files)!=5:
        raise RuntimeError('missing protected read-only physical exports')
    logic, macros = defaultdict(list), {}
    for path in files:
        text = path.read_text(encoding='utf-8')
        for name, x, y in re.findall(r'#?define_attribute \{(?:i:)?([^}]+)\} \{PAP_LOC\} \{CLM\w*_(\d+)_(\d+):[^}]+\}', text):
            # Packed implementation suffix is not part of the mapped instance name.
            logical = re.sub(r'/(?:opit_.*|gateop(?:_\d+)?)$', '', name)
            logic[logical].append((int(x), int(y)))
        for name, kind, x, y in re.findall(r'def_inst_site \{([^}]+)\} (APM|DRM)_(\d+)_(\d+)', text):
            macros[name] = {'kind': kind, 'xy': (int(x), int(y))}
    compute = (RTL / 'P125AdaptiveCompute.sv').read_text(encoding='utf-8')
    operands = defaultdict(list)
    for logical, sites in logic.items():
        match = re.fullmatch(re.escape(PREFIX) + r'(local[AB](?:_\d+)*?)(?:_copy(?:_\d+)?)?\[\d+\]', logical)
        if match:
            operands[match[1]].extend(sites)
    pairs = re.findall(r'bbl_mac2_s8_exact\s*#\(.*?\)\s+(pair(?:_\d+)?)\s*\((.*?)\);', compute, re.S)
    operand_edges, missing, apm_groups = [], [], defaultdict(list)
    for name, body in pairs:
        pins = dict(re.findall(r'\.(\w+)\s*\(([^()]*)\)', body))
        macro = macros.get(PREFIX + name + '/u_low/u_apm/gopapm')
        if not macro:
            missing.append(name)
            continue
        index = 0 if name == 'pair' else int(name.split('_')[1])
        apm_groups[index//128].append(macro['xy'])
        for pin in ('a0', 'b0', 'b1'):
            bus = pins[pin].strip()
            points = operands.get(bus, [])
            if not points:
                continue
            distances = [abs(x - macro['xy'][0]) + abs(y - macro['xy'][1]) for x, y in points]
            operand_edges.append({'pair': name, 'port': pin, 'rtl_operand': bus,
                                  'apm_site': macro['xy'], 'operand_ff_sites': sorted(set(points)),
                                  'max_manhattan_sites': max(distances),
                                  'min_manhattan_sites': min(distances)})
    vm = BASE / 'prj_tasks/syn_1/synthesize/d750_b044_lcd_touch_integration_syn.vm'
    selected = modules(vm, ['DMA4DDR_ctrl_v1', 'P125AdaptiveCompute', 'p125_mirror_writeback'])
    mapped = {}
    for module, text in selected.items():
        primitive_cells = cells(text)
        outputs = {'Q', 'Z', 'Z5', 'Z6', 'P', 'DOA', 'DOB', 'CPO', 'CXO', 'COUT'}
        drivers, loads = {}, defaultdict(list)
        for cell in primitive_cells:
            for pin, net in cell['pins'].items():
                if simple_net(net):
                    if pin in outputs:
                        drivers[net] = {'instance': cell['instance'], 'kind': cell['kind'], 'pin': pin}
                    else:
                        loads[net].append({'instance': cell['instance'], 'kind': cell['kind'], 'pin': pin})
        nets = []
        root = {'DMA4DDR_ctrl_v1': 'u_dma/', 'P125AdaptiveCompute': PREFIX,
                'p125_mirror_writeback': 'g_npu.u_npu_endpoint/engine/chain_writer/'}[module]
        for net, sinks in loads.items():
            if any(s['pin'] in ('CLK', 'CLKA', 'CLKB') for s in sinks) or len(sinks) < 8:
                continue
            driver = drivers.get(net)
            nodes = ([driver] if driver else []) + sinks
            points = [xy for node in nodes for xy in logic.get(root + node['instance'], [])]
            bounds = [min(x for x, y in points), min(y for x, y in points),
                      max(x for x, y in points), max(y for x, y in points)] if points else None
            nets.append({'net': net, 'fanout_pins': len(sinks), 'driver': driver,
                         'load_pin_types': dict(Counter(s['pin'] for s in sinks)),
                         'site_coverage_nodes': sum(bool(logic.get(root + n['instance'])) for n in nodes),
                         'site_bounds': bounds, 'example_loads': sinks[:3]})
        nets.sort(key=lambda n: n['fanout_pins'], reverse=True)
        local_edges = []
        for net, sinks in loads.items():
            driver = drivers.get(net)
            if not driver:
                continue
            start = logic.get(root + driver['instance'], [])
            for sink in sinks:
                end = logic.get(root + sink['instance'], [])
                if sink['pin'] in ('CLK', 'CLKA', 'CLKB') or not start or not end:
                    continue
                distance = max(abs(a-c)+abs(b-d) for a,b in start for c,d in end)
                local_edges.append({'net': net, 'driver': driver, 'sink': sink,
                                    'driver_sites': start, 'sink_sites': end,
                                    'manhattan_sites': distance})
        local_edges.sort(key=lambda e:e['manhattan_sites'], reverse=True)
        mapped[module] = {'primitive_count': len(primitive_cells), 'highest_fanout_nonclock': nets[:18],
                          'located_primitive_edges': stats([e['manhattan_sites'] for e in local_edges]),
                          'longest_located_edges': local_edges[:24]}
        if module == 'DMA4DDR_ctrl_v1':
            mapped[module]['write_data_cone'] = output_cone(
                primitive_cells, ['O_fdma_wdata[%d]' % i for i in range(256)], logic, root)
            mapped[module]['write_strobe_cone'] = output_cone(
                primitive_cells, ['O_fdma_wstrb[%d]' % i for i in range(32)], logic, root)
        if module == 'P125AdaptiveCompute':
            shadow = [c for c in primitive_cells if c['kind'].startswith('GTP_DFF')
                      and re.match(r'shadow_\d+_\d+\[', c['instance'])]
            mapped[module]['shadow_ff'] = {'count':len(shadow),
                'with_exported_locations':sum(bool(logic.get(root+c['instance'])) for c in shadow)}
            shadow_edges = []
            for cell in shadow:
                match = re.fullmatch(r'_(pair(?:_\d+)?)_s[01]\[\d+\]', cell['pins'].get('D',''))
                if not match:
                    continue
                macro = macros.get(PREFIX + match[1] + '/u_low/u_apm/gopapm')
                points = logic.get(root+cell['instance'], [])
                if macro and points:
                    xy = macro['xy']
                    shadow_edges.append({'pair':match[1], 'shadow':cell['instance'],
                        'data_net':cell['pins']['D'], 'apm_site':xy, 'ff_sites':points,
                        'manhattan_sites':max(abs(x-xy[0])+abs(y-xy[1]) for x,y in points)})
            shadow_edges.sort(key=lambda e:e['manhattan_sites'], reverse=True)
            mapped[module]['apm_to_shadow'] = {'stats':stats([e['manhattan_sites'] for e in shadow_edges]),
                'longest_edges':shadow_edges[:16]}
            mapped[module]['output_data_cone'] = output_cone(
                primitive_cells, ['io_outData[%d]'%i for i in range(1024)], logic, root)
    cgs = BASE / 'prj_tasks/pnr_1/place_route/place.cgs'
    raw = json.loads(cgs.read_text())
    windows = []
    for row in raw[1:]:
        values = dict(zip(raw[0]['name'], row['display']))
        if values['Window'] not in ('window11', 'window1', 'window27'):
            continue
        regions = row['region']
        inside = lambda xy: any(x1 <= xy[0] <= x2 and y1 <= xy[1] <= y2 for x1, y1, x2, y2 in regions)
        local_macros = {n: v for n, v in macros.items() if inside(v['xy'])}
        local_logic = {n: sites for n, sites in logic.items() if any(inside(p) for p in sites)}
        windows.append({'report': values, 'regions': regions, 'contribution': row['cell_name'],
                        'actual_macros': local_macros,
                        'logic_instances_with_sites': len(local_logic),
                        'operand_edges_to_local_apm': [e for e in operand_edges if inside(e['apm_site'])],
                        'logic_examples': list(local_logic.items())[:15]})
    operand_edges.sort(key=lambda e: e['max_manhattan_sites'], reverse=True)
    result = {'scope': 'EXISTING_MAPPED_CONNECTIVITY_AND_PLACED_SITES_NOT_ROUTED_WIRE_CAUSALITY',
              'input_sha256': {str(p): sha(p) for p in files + [vm, cgs, RTL / 'P125AdaptiveCompute.sv']},
              'actual_macro_counts': dict(Counter(v['kind'] for v in macros.values())),
              'drm36_equivalent_from_instances': sum(.5 if '18k' in n else 1 for n,v in macros.items() if v['kind']=='DRM'),
              'pair_instances': len(pairs), 'pairs_missing_apm_site': missing,
              'operand_port_edges_expected': len(pairs)*3,
              'mesh_apm_distribution': {str(k):{'count':len(v),
                  'columns':dict(Counter(x for x,y in v)),
                  'bounds':[min(x for x,y in v),min(y for x,y in v),max(x for x,y in v),max(y for x,y in v)]}
                  for k,v in apm_groups.items()},
              'operand_register_to_apm_edges': stats([r['max_manhattan_sites'] for r in operand_edges]),
              'operand_edges_by_port': {pin:stats([r['max_manhattan_sites'] for r in operand_edges if r['port']==pin])
                                       for pin in ('a0','b0','b1')},
              'longest_operand_edges': operand_edges[:30], 'windows': windows, 'mapped': mapped,
              'limitations': ['Site Manhattan distance is geometric evidence, not routed length or delay.',
                             'Packed logic aliases may be omitted; report actual coverage and never invent locations.',
                             'Module congestion percentages do not identify individual routed nets.',
                             'A macro coordinate denotes the macro site; two legal upper/lower APM slots can share x/y.',
                             '405 physical DRM instances comprise380x36k+25x18k=392.5 DRM36 equivalents.',
                             'Missing operand FF aliases and continuous assignments limit complete bit-level output-cone coverage.',
                             'Data operand edges use source instance ports matched to exact surviving APM hierarchy.']}
    write(OUT / 'CONNECTIVITY.json', result)
    print(json.dumps({k: result[k] for k in ('actual_macro_counts', 'pair_instances',
                      'pairs_missing_apm_site', 'operand_register_to_apm_edges')}, indent=2))


if __name__ == '__main__':
    main()
