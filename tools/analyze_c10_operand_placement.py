"""Read-only same-seed Place comparison, including matched operand byte edges."""
import json
from pathlib import Path
import re
import subprocess

from analyze_c10_interconnect import PREFIX, modules, stats
from run_c10_boot_placement import PDS, REPO, TOP, read, sha, write
from summarize_c10_placement import parse

ROOT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/operand_groups_r1')
BASE = ROOT.parent / 'capture_fanout_r1'
EVIDENCE = REPO / 'evidence/C10_OPERAND_GROUPS_20261029'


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
    synth = ROOT / 'soc_synth_initialized'
    result = read(ROOT / 'placement_r1/RESULT.json')
    if result['status'] != 'PASS_PLACE_ONLY':
        raise RuntimeError('completed Place required')
    out = ROOT / 'physical_review'
    out.mkdir(exist_ok=False)
    project = synth / 'capacity_soc.pds'
    placed = synth / f'prj_tasks/pnr_1/place_route/{TOP}_plc.adf'
    protected = {str(p): sha(p) for p in (project, placed)}
    script = out / 'export.tcl'
    script.write_text('''open_project {%s}
set_option max_threads 8
open_design -action place
generate_constraint -file {%s} -dev_unit APM -detail
generate_constraint -file {%s} -logic -detail -module_inst g_npu.u_npu_endpoint/engine/shared/compute
puts "OPERAND_READONLY_EXPORT_NO_FLOW_NO_SAVE"
exit
''' % (project.as_posix(), (out / 'placed_APM.pcf').as_posix(), (out / 'compute.pcf').as_posix()))
    with (out / 'export.log').open('wb') as stream:
        code = subprocess.run([str(PDS), '-file', str(script)], cwd=out, stdout=stream,
                              stderr=subprocess.STDOUT, timeout=180).returncode
    if code or 'OPERAND_READONLY_EXPORT_NO_FLOW_NO_SAVE' not in (out / 'export.log').read_text(errors='replace'):
        raise RuntimeError('read-only export failed; retain first failure')
    if any(sha(Path(p)) != digest for p, digest in protected.items()):
        raise RuntimeError('read-only inspection changed protected input')
    baseline, candidate = [parse(p / 'prj_tasks/pnr_1/place_route/place.cgs')
                           for p in (BASE / 'soc_synth_initialized', synth)]
    old_edges, old_sources = geometry(BASE / 'read_only_physical_exports',
        BASE / f'soc_synth_initialized/prj_tasks/syn_1/synthesize/{TOP}_syn.vm')
    new_edges, new_sources = geometry(out, synth / f'prj_tasks/syn_1/synthesize/{TOP}_syn.vm')
    common = old_edges.keys() & new_edges.keys()
    common_stats = {port: {'edges': sum(pin == port for _, pin in common),
                          'baseline': stats([old_edges[k] for k in common if k[1] == port]),
                          'candidate': stats([new_edges[k] for k in common if k[1] == port])}
                    for port in ('a0', 'b0', 'b1')}
    record = {'scope': 'SAME_SEED_PLACE_AND_GEOMETRIC_BYTE_EDGES_NOT_ROUTED_LENGTH_OR_STA',
              'baseline': baseline, 'candidate': candidate,
              'matched_operand_edges': common_stats,
              'baseline_geometry': old_sources, 'candidate_geometry': new_sources,
              'protected_hashes_unchanged': protected, 'route_authorized': False,
              'decision': 'ENGINEER_REVIEW_ALL_WINDOWS_WIRE_LENGTH_PATHS_NO_AUTOMATIC_ROUTE',
              'limitations': ['Byte-edge distance uses surviving FF aliases; compare only identical pair/port intersection.',
                             'Geometry is not routed length or an identification of blocked router nets.',
                             'Replicated sampling-input, clock and CE pressure is assessed by global Place, not this byte-edge subset.']}
    write(EVIDENCE / 'PLACEMENT_COMPARISON.json', record)
    print(json.dumps({'baseline_worst': baseline['worst_windows'][0]['congestion_percent'],
                      'candidate_worst': candidate['worst_windows'][0]['congestion_percent'],
                      'windows_over_100': [baseline['windows_over_100_percent'], candidate['windows_over_100_percent']],
                      'matched_operand_edges': common_stats}))


if __name__ == '__main__':
    main()
