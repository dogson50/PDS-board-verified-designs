"""Compare PDS placement congestion windows without claiming routability."""
import argparse
import hashlib
import json
from pathlib import Path
import re


def parse(path):
    data = path.read_bytes()
    items = json.loads(data)
    title = items[0]['name']
    windows = []
    for item in items[1:]:
        row = dict(zip(title, item['display']))
        windows.append({'values': row, 'region': item['region'], 'cells': item['cell_name'],
                        'congestion_percent': float(row['Congestion'].rstrip('%'))})
    windows.sort(key=lambda row: row['congestion_percent'], reverse=True)
    run_log = path.parent / 'run_place.log'
    metrics = {}
    if run_log.exists():
        log = run_log.read_text(errors='replace')
        final = re.findall(r'Stage: after EP_FP \| Performance: WL =\s*(\d+) ; TNS =\s*(-?\d+) ; WNS =\s*(-?\d+)', log)
        if final:
            metrics['final_ep_fp'] = dict(zip(('wire_length_raw', 'tns_raw', 'wns_raw'), map(int, final[-1])))
        metrics['scope'] = 'PLACER_INTERNAL_COST_AND_TIMING_ESTIMATE_NOT_ROUTED_STA'
        metrics['log_sha256'] = hashlib.sha256(run_log.read_bytes()).hexdigest()
    report = next(path.parent.glob('*.plr'), None)
    if report:
        rows = []
        for line in report.read_text(errors='replace').splitlines():
            fields = [part.strip() for part in line.split('|')]
            if len(fields) > 7 and '(' in fields[1] and all(re.fullmatch(r'[\d.]+', v) for v in fields[2:7]):
                if float(fields[6]) >= 4 or float(fields[5]) >= 8:
                    rows.append(dict(zip(('instance', 'lut', 'ff', 'lutram', 'apm', 'drm'), fields[1:7])))
        metrics['macro_heavy_hierarchy_rows'] = rows
        metrics['hierarchy_note'] = 'Inclusive module rows overlap and must not be summed'
    return {'path': str(path), 'sha256': hashlib.sha256(data).hexdigest(),
            'windows_over_100_percent': sum(row['congestion_percent'] > 100 for row in windows),
            'reported_windows': len(windows), 'worst_windows': windows[:10],
            'windows_over_200_percent': [row for row in windows if row['congestion_percent'] > 200],
            'placement_metrics': metrics}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--baseline', type=Path, required=True)
    ap.add_argument('--candidate', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--min-worst-reduction-percent', type=float, default=0)
    args = ap.parse_args()
    baseline, candidate = parse(args.baseline), parse(args.candidate)
    reduction = 100 * (1 - candidate['worst_windows'][0]['congestion_percent'] /
                       baseline['worst_windows'][0]['congestion_percent'])
    gate_failed = (candidate['worst_windows'][0]['congestion_percent'] > 200
                   or reduction < args.min_worst_reduction_percent)
    result = {'scope': 'PLACEMENT_CONGESTION_ESTIMATE_NOT_ROUTE_OR_STA',
              'baseline': baseline, 'candidate': candidate,
              'worst_congestion_reduction_percent': round(reduction, 6),
              'minimum_worst_reduction_percent': args.min_worst_reduction_percent,
              'physical_gate_passed': not gate_failed,
              'decision': 'NO_ROUTE_HIGH_ESTIMATED_LOCAL_CONGESTION'
                          if candidate['worst_windows'][0]['congestion_percent'] > 200
                          else 'NO_ROUTE_INSUFFICIENT_CONGESTION_IMPROVEMENT' if gate_failed
                          else 'MANUAL_PHYSICAL_REVIEW_REQUIRED_NOT_AUTOMATIC_ROUTE',
              'threshold_reason': 'Exploratory stop rule: demand above twice estimated capacity is too high for an expensive blind Route; not a vendor guarantee of Route failure'}
    args.out.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'decision': result['decision'],
                      'baseline_worst_percent': baseline['worst_windows'][0]['congestion_percent'],
                      'candidate_worst_percent': candidate['worst_windows'][0]['congestion_percent'],
                      'baseline_candidate_windows_over_100_percent': [baseline['windows_over_100_percent'], candidate['windows_over_100_percent']]}, indent=2))


if __name__ == '__main__':
    main()
