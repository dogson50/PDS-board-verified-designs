"""Measure next-line demand locality from the behavioral-memory fill trace.

This is trace analysis only. It does not claim a prefetch was issued or that
the current one-outstanding L2 can hide the extra request.
Legacy RESULT field 'future_next_line_coverage' is an address-candidate ratio,
not achieved prefetch coverage. Histogram bin 8 means distance >= 8 misses.
See analyze_breakthrough.py for a separate timestamp-based diagnostic.
"""
from pathlib import Path
from collections import Counter
import argparse, csv, json

def analyze(path):
    rows=list(csv.DictReader(path.open(newline='')))
    rows=[r for r in rows if r.get('phase')=='1' and r.get('miss')=='1']
    lines=[int(r['address'],16)&~31 for r in rows]
    distances=[]
    for i,line in enumerate(lines):
        try: distances.append(lines[i+1:].index(line+32)+1)
        except ValueError: pass
    hist=Counter(min(d,8) for d in distances)
    return dict(trace=str(path),misses=len(lines),unique_miss_lines=len(set(lines)),
                repeated_miss_lines=len(lines)-len(set(lines)),
                future_next_line_candidates=len(distances),
                future_next_line_coverage=len(distances)/len(lines),
                immediate_next_line_candidates=sum(d==1 for d in distances),
                immediate_next_line_fraction=sum(d==1 for d in distances)/len(lines),
                within_two_misses=sum(d<=2 for d in distances),
                within_four_misses=sum(d<=4 for d in distances),
                distance_histogram={str(k):v for k,v in sorted(hist.items())},
                interpretation='coverage assumes a prefetch is issued for every miss; no prefetch was issued; one-outstanding L2 cannot overlap demand and prefetch without a new buffer/protocol')

if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('--input-root',type=Path,required=True);ap.add_argument('--output',type=Path,required=True)
    a=ap.parse_args();out={}
    for mode in ['performance','validation']:
        out[mode]=analyze(a.input_root/f'{mode}_beat2/fill_trace.csv')
    a.output.write_text(json.dumps(out,indent=2)+'\n');print(json.dumps(out,indent=2))
