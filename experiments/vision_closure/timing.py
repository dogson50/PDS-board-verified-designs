"""Read actual PDS multi-corner databases, without converting exceptions to PASS."""
import argparse
from pathlib import Path
import re
import xml.etree.ElementTree as ET

import run as c


def tables(path):
    result = []
    for table in ET.parse(path).getroot().iter('table'):
        heads = [x.text or '' for x in table.findall('./column_headers/data')]
        result.append({'title': table.get('title'), 'rows': [dict(zip(heads,
            [x.text or '' for x in row.findall('data')])) for row in table.findall('row')]})
    return result


def extract(folder, stage, output):
    roots = list(folder.rglob('report_timing_slow_setup.db'))
    roots = [p.parent for p in roots if '/' + stage + '/' in p.as_posix()]
    if len(roots) != 1:
        raise RuntimeError('ambiguous/missing actual timing database: ' + str(roots))
    root = roots[0]
    summary, worst, sources, metadata = {}, {}, {}, {}
    for corner in ['slow', 'fast']:
        for check in ['setup', 'hold', 'recovery', 'removal']:
            key = corner + '/' + check
            for is_path in [False, True]:
                p = root / ('report_timing_' + corner + ('_path_' if is_path else '_') + check + '.db')
                rows = tables(p)[0]['rows']
                sources[str(p)] = c.sha(p)
                if not is_path:
                    summary[key] = rows
                else:
                    selected = {}
                    for row in rows:
                        pair = row['Launch Clock'] + '/' + row['Capture Clock']
                        if pair not in selected or float(row['Slack']) < float(selected[pair]['Slack']):
                            selected[pair] = row
                    worst[key] = selected
    for p in root.glob('*.db'):
        if p.name in ['check_timing_summary.db', 'report_timing_clock_summary.db', 'report_clock_interaction.db',
                      'report_timing_settings.db', 'report_timing_slow_mpw.db', 'report_timing_fast_mpw.db']:
            parsed = tables(p)
            metadata[p.name] = parsed[:1] if p.name.endswith('_mpw.db') else parsed
            sources[str(p)] = c.sha(p)
    failing = {key: [r for r in rows if int(r['Failing Endpoints'])] for key, rows in summary.items()}
    result = {'status': 'FAIL_REPORTED_TIMING' if any(failing.values()) else 'PASS_REPORTED_TIMING_IO_CDC_SIGNOFF_SEPARATE',
              'database_root': str(root), 'summaries': summary, 'worst_paths': worst,
              'failing_clock_pairs': failing, 'metadata': metadata, 'source_sha256': sources,
              'limits': 'Actual PDS timing summaries; no BOARD qualification or implied signoff of missing IO constraints.'}
    c.write(output, result)
    for key, rows in failing.items():
        print(key, rows)
    print(result['status'])


def report(stage):
    from implementation import OUT, PROJECT
    record = c.read(OUT / 'RESULT.json')
    if record['status'] != 'PASS_' + stage.upper():
        raise RuntimeError('not a completed physical stage')
    folder = OUT / (stage + '_timing')
    folder.mkdir(exist_ok=False)
    protected = {row['path']: row['sha256'] for row in record['physical_artifacts']}
    protected[str(PROJECT)] = c.sha(PROJECT)
    script = folder / 'report.tcl'
    script.write_text('open_project {' + PROJECT.as_posix() + '}\nset_option max_threads 8\n'
        'open_design -action ' + stage + '\n'
        'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\n'
        'puts "CLOSURE_MATCHED_IMPLEMENTATION_TIMING_COMPLETE"\nexit\n')
    step = c.step(folder, 'report', [c.PDS, '-file', script], 420)
    log = (folder / 'report.log').read_text(errors='replace')
    if step['exit_code'] or '\nE:' in log or 'CLOSURE_MATCHED_IMPLEMENTATION_TIMING_COMPLETE' not in log:
        raise RuntimeError('actual timing report failed')
    for name, digest in protected.items():
        if c.sha(name) != digest:
            raise RuntimeError('read-only report mutated physical database')
    extract(OUT, stage, c.EVIDENCE / ('TIMING_' + stage.upper() + '.json'))
    c.verify()


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('action', choices=['resta2', 'resta3', 'resta4', 'resta5', 'route', 'route_optimize', 'place'])
    a = p.parse_args()
    if a.action.startswith('resta'):
        extract(c.OUT / ('resta_r' + a.action[-1]), 'route', c.EVIDENCE / (a.action.upper() + '.json'))
    else:
        report(a.action)
