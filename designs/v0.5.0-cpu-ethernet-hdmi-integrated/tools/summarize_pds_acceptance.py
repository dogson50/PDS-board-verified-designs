"""Machine-readable timing/resource assessment from final PDS XML reports."""
import argparse
import json
from pathlib import Path
import xml.etree.ElementTree as ET

ap = argparse.ArgumentParser()
ap.add_argument('build')
ap.add_argument('--prefix', required=True)
args = ap.parse_args()
root = Path(__file__).resolve().parents[1]
task = root / 'project' / args.build / 'prj_tasks/pnr_1'
reports = task / 'report_timing/report_db'
checks = {}
for corner in ('slow', 'fast'):
    for kind in ('setup', 'hold', 'recovery', 'removal', 'mpw', 'skew'):
        path = reports / ('report_timing_%s_%s.db' % (corner, kind))
        rows = [[d.text for d in row.findall('data')]
                for row in ET.parse(str(path)).findall('.//table/row')]
        slack_column = 1 if kind == 'mpw' else 2
        values = []
        for row in rows:
            if len(row) <= slack_column:
                continue
            try:
                slack = float(row[slack_column])
            except (ValueError, TypeError):
                continue
            values.append((slack, row))
        assert values, 'Missing timing measurements: ' + str(path)
        checks[corner + '_' + kind] = {
            'worst_slack_ns': min(v[0] for v in values),
            'violations': [v[1] for v in values if v[0] < 0],
            'clock_groups': len(values)}

usage = ET.parse(str(task / 'place_route/report_db/route_opt_resource_usage.db'))
resources = {}
for row in usage.findall('./table/row'):
    data = [d.text for d in row.findall('data')]
    resources[data[0]] = dict(used=int(data[1]), available=int(data[2]))
for name in ('LUT', 'FF'):
    selected = []
    for parent in usage.findall('./table/row'):
        if parent.find('data').text in ('CLMA', 'CLMS'):
            selected.extend(r for r in parent.findall('row') if r.find('data').text == name)
    resources[name] = {
        'used': sum(int(r.findall('data')[1].text) for r in selected),
        'available': sum(int(r.findall('data')[2].text) for r in selected)}
utilization = ET.parse(str(task / 'place_route/report_db/route_opt_resource_utilization.db'))
headers = [d.text for d in utilization.findall('./table/column_headers/data')]
entity = [d.text for d in utilization.findall('./table/row/data')]
audit = {}
for row in ET.parse(str(reports / 'check_timing_summary.db')).findall('./table/row'):
    data = [d.text for d in row.findall('data')]
    if len(data) == 2 and data[1].isdigit():
        audit[data[0]] = int(data[1])
result = {
    'build': args.build,
    'timing_status': 'FAIL' if any(c['violations'] for c in checks.values()) else 'PASS',
    'checks': checks,
    'resources_physical': resources,
    'entity_utilization': dict(zip(headers, entity)),
    'check_timing': audit,
    'external_io_budget_status': 'PENDING',
    'board_acceptance': 'PENDING',
    'release_status': 'CANDIDATE_UNVERIFIED'}
out = root / 'evidence/build' / (args.prefix + '_acceptance.json')
out.write_text(json.dumps(result, indent=2), encoding='utf-8')
print(json.dumps({'output': str(out), 'timing_status': result['timing_status'],
                  'worst_slack_ns': {k:v['worst_slack_ns'] for k,v in checks.items()},
                  'LUT':resources['LUT'], 'FF':resources['FF'],
                  'DRM_grid':resources['DRM(grid)'], 'check_timing':audit}, indent=2))
