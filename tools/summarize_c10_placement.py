"""Compare PDS placement congestion windows without claiming routability."""
import argparse
import hashlib
import json
from pathlib import Path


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
    return {'path': str(path), 'sha256': hashlib.sha256(data).hexdigest(),
            'windows_over_100_percent': sum(row['congestion_percent'] > 100 for row in windows),
            'reported_windows': len(windows), 'worst_windows': windows[:10]}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--baseline', type=Path, required=True)
    ap.add_argument('--candidate', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    args = ap.parse_args()
    baseline, candidate = parse(args.baseline), parse(args.candidate)
    result = {'scope': 'PLACEMENT_CONGESTION_ESTIMATE_NOT_ROUTE_OR_STA',
              'baseline': baseline, 'candidate': candidate,
              'decision': 'NO_ROUTE_HIGH_ESTIMATED_LOCAL_CONGESTION'
                          if candidate['worst_windows'][0]['congestion_percent'] > 200
                          else 'MANUAL_PHYSICAL_REVIEW_REQUIRED_NOT_AUTOMATIC_ROUTE',
              'threshold_reason': 'Exploratory stop rule: demand above twice estimated capacity is too high for an expensive blind Route; not a vendor guarantee of Route failure'}
    args.out.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'decision': result['decision'],
                      'baseline_worst_percent': baseline['worst_windows'][0]['congestion_percent'],
                      'candidate_worst_percent': candidate['worst_windows'][0]['congestion_percent'],
                      'baseline_candidate_windows_over_100_percent': [baseline['windows_over_100_percent'], candidate['windows_over_100_percent']]}, indent=2))


if __name__ == '__main__':
    main()
