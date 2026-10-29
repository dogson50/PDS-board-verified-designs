"""Extract actual timing summaries and worst reported paths from a PDS SNR."""
import argparse
import hashlib
import json
from pathlib import Path
import re


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--report', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    args = ap.parse_args()
    digest = hashlib.sha256()
    summaries = {}
    paths = {}
    section = None
    block = []
    line_number = 0
    block_start = 0

    def consume():
        text = ''.join(block)
        slack = re.search(r'^\s*Slack \((\w+)\)\s+(-?[\d.]+)', text, re.M)
        clocks = re.findall(r'^\s*Clock (\S+) \((?:rising|falling) edge\)', text, re.M)
        kind = re.search(r'^Path Type\s*:\s*(.+)', text, re.M)
        if not slack or len(clocks) != 2 or not kind:
            return
        key = '|'.join([kind.group(1).strip(), clocks[0], clocks[1]])
        value = float(slack.group(2))
        if key not in paths or value < paths[key]['slack_ns']:
            paths[key] = {
                'slack_ns': value, 'status': slack.group(1), 'line': block_start,
                'startpoint': re.search(r'^Startpoint\s*:\s*(.+)', text, re.M).group(1),
                'endpoint': re.search(r'^Endpoint\s*:\s*(.+)', text, re.M).group(1),
                'raw': text,
            }

    with args.report.open('rb') as stream:
        for raw in stream:
            digest.update(raw)
            line_number += 1
            line = raw.decode('utf-8', errors='replace')
            heading = re.match(r'^(Setup|Hold|Recovery|Removal|Skew|Minimum Pulse Width) Summary\((.+)\):', line)
            if heading:
                section = heading.group(1) + '|' + heading.group(2)
                summaries[section] = []
            elif section and line.startswith('===='):
                section = None
            elif section:
                row = re.match(r'^\s*(\S+)\s+(\S+)\s+(-?[\d.]+)\s+(-?[\d.]+)\s+(\d+)\s+(\d+)\s*$', line)
                if row:
                    summaries[section].append({
                        'launch': row.group(1), 'capture': row.group(2),
                        'worst_ns': float(row.group(3)), 'total_ns': float(row.group(4)),
                        'failing_endpoints': int(row.group(5)), 'total_endpoints': int(row.group(6)),
                    })
            if line.startswith('Startpoint'):
                consume()
                block = [line]
                block_start = line_number
            elif block:
                block.append(line)
    consume()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    raw_paths = args.out.with_suffix('.paths.txt')
    raw_paths.write_text('\n'.join(f'REPORT_LINE {p["line"]}\n{p["raw"]}' for p in paths.values()), encoding='utf-8')
    result = {
        'scope': 'SYNTHESIS_ESTIMATES_NOT_PLACED_ROUTED_MULTICORNER_STA',
        'report': str(args.report), 'report_sha256': digest.hexdigest(),
        'summaries': summaries,
        'worst_reported_paths': {k: {n: v for n, v in p.items() if n != 'raw'} for k, p in paths.items()},
        'raw_paths': str(raw_paths),
        'unreported_paths': 'Not inferred to pass; original PDS max_path/nworst limit still applies',
    }
    args.out.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'violated_summary_rows': {k: [r for r in rows if r['worst_ns'] < 0]
                      for k, rows in summaries.items() if any(r['worst_ns'] < 0 for r in rows)},
                      'worst_path_groups': len(paths)}, indent=2))


if __name__ == '__main__':
    main()
