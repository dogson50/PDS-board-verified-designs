"""Attribute capacity changes to actual mapped primitive instances, not log hits."""
import argparse
from bisect import bisect_right
from collections import Counter
import hashlib
import json
from pathlib import Path
import re


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def parse(folder):
    vm = next(folder.glob('*_syn.vm'))
    report = next(p for p in folder.glob('*.snr') if '_exception' not in p.name)
    text = vm.read_text(errors='replace')
    modules = list(re.finditer(r'(?m)^module\s+(\S+)', text))
    starts = [m.start() for m in modules]
    instances = []
    groups = Counter()
    for m in re.finditer(r'\b(GTP_DRM(?:36|18)K_E1)\s*/\*\s*(.*?)\s*\*/', text):
        module = modules[bisect_right(starts, m.start()) - 1].group(1)
        name = m.group(2)
        group = module
        if module == 'p125_graph74_frontend':
            group += '/' + next((key for key in ('abank', 'paired_weight_pages', 'shared_weight_pages') if key in name), 'other')
        equivalent = 1 if m.group(1) == 'GTP_DRM36K_E1' else 0.5
        groups[group] += equivalent
        instances.append({'module': module, 'name': name, 'primitive': m.group(1)})
    report_text = report.read_text(errors='replace')
    total = float(re.search(r'Total DRMs =\s*([\d.]+)', report_text).group(1))
    if sum(groups.values()) != total:
        raise RuntimeError('primitive enumeration does not match mapped report: ' + str(folder))
    primitive_counts = dict(Counter(row['primitive'] for row in instances))
    return {'netlist': str(vm), 'netlist_sha256': sha(vm), 'report_sha256': sha(report),
            'drm_equivalent': total, 'primitive_counts': primitive_counts,
            'groups': dict(groups), 'instances': instances}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--baseline', type=Path, required=True)
    ap.add_argument('--candidate', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    args = ap.parse_args()
    baseline, candidate = parse(args.baseline), parse(args.candidate)
    delta = [{'module_or_storage': name, 'baseline_drm': baseline['groups'].get(name, 0),
              'candidate_drm': candidate['groups'].get(name, 0),
              'delta': candidate['groups'].get(name, 0) - baseline['groups'].get(name, 0)}
             for name in sorted(baseline['groups'].keys() | candidate['groups'].keys())
             if candidate['groups'].get(name, 0) != baseline['groups'].get(name, 0)]
    result = {'scope': 'ACTUAL_SYNTHESIS_NETLIST_PRIMITIVE_ENUMERATION_NOT_PHYSICAL_LOCATION',
              'baseline': baseline, 'candidate': candidate, 'changes': delta,
              'net_delta': candidate['drm_equivalent'] - baseline['drm_equivalent'],
              'sum_check': 'PASS_PRIMITIVE_ENUMERATION_EQUALS_EACH_MAPPED_REPORT'}
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps({'changes': delta, 'net_delta': result['net_delta']}, indent=2))


if __name__ == '__main__':
    main()
