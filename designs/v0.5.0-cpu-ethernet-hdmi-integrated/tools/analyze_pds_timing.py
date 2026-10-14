"""Stream PDS text timing reports; preserve worst path for each clock/check pair."""
from pathlib import Path
import argparse
import json
import re
import xml.etree.ElementTree as ET

ap = argparse.ArgumentParser()
ap.add_argument('build')
ap.add_argument('--prefix', required=True)
args = ap.parse_args()
root = Path(__file__).resolve().parents[1]
build = root / 'project' / args.build / 'prj_tasks/pnr_1/report_timing'
out = root / 'evidence/build'
summary = {}
for p in (build/'report_db').glob('report_timing_*.db'):
    if re.search(r'_(slow|fast)_(setup|hold|recovery|removal|mpw|skew)\.db$', p.name):
        tree = ET.parse(str(p))
        rows = [[d.text for d in row.findall('data')] for row in tree.findall('.//table/row')]
        summary[p.stem] = rows
(out/(args.prefix+'_timing_summary.json')).write_text(json.dumps(summary, indent=2), encoding='utf-8')
worst = {}
cpu_paths = []
block = []
with (build/'c09_b044_integrated_top.rtr').open(encoding='utf-8', errors='replace') as f:
    for line in f:
        if line.startswith('Startpoint'):
            block = [line]
        elif block:
            block.append(line)
            m = re.match(r'\s*Slack\s*(?:\([^)]*\))?\s*:?\s*(-?\d+\.\d+)', line, re.I)
            if m:
                s = ''.join(block)
                clocks = re.findall(r'^ Clock (\S+) \(', s, re.M)
                type_match = re.search(r'Path Type\s*:\s*(.*)', s)
                class_match = re.search(r'Path Class\s*:\s*(.*)', s)
                if not type_match or not class_match:
                    block = []
                    continue
                ptype = type_match.group(1)
                pclass = class_match.group(1)
                key = tuple(clocks[:2]) + (ptype, pclass)
                slack = float(m.group(1))
                if key not in worst or slack < worst[key][0]:
                    worst[key] = (slack, s)
                if (clocks[:2] == ['soc_clk_200', 'soc_clk_200'] and
                    ptype.startswith('max') and pclass == 'sequential timing path'):
                    cpu_paths.append((slack, s))
                block = []
paths = sorted(worst.values(), key=lambda v:v[0])
(out/(args.prefix+'_critical_paths.txt')).write_text('\n\n'.join(s for _,s in paths), encoding='utf-8')
seen = set()
unique = []
for slack,s in sorted(cpu_paths):
    ep = re.search(r'Endpoint\s*:\s*(.*)', s).group(1)
    key = re.sub(r'\[[0-9:]+\]', '[]', ep)
    if key not in seen:
        seen.add(key)
        unique.append(s)
    if len(unique) >= 12:
        break
(out/(args.prefix+'_cpu_paths.txt')).write_text('\n\n'.join(unique), encoding='utf-8')
for key,(slack,s) in sorted(worst.items(), key=lambda v:v[1][0]):
    if slack < 0:
        print(slack, key, *s.splitlines()[:2], sep=' | ')
