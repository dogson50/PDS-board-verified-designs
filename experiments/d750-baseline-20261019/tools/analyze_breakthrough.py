"""Reproduce timing-path and next-line timing diagnostics; no hardware changes.

The trace calculations hold baseline demand timestamps fixed. They are neither
a prefetch simulation nor a CPU-stall measurement. Report counts are samples of
the paths emitted by PDS, not counts of all endpoints in the implementation.
"""
from pathlib import Path
from collections import Counter
import argparse
import csv
import gzip
import hashlib
import json
import re
import statistics


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def family(text):
    if 'u_boot_sram' in text:
        return 'boot_sram_return_or_control'
    if 'LsuL1Plugin' in text or 'd2el_cache_mux' in text:
        return 'l1d_lookup_or_return'
    if 'u_peripherals' in text:
        return 'peripheral'
    if 'jalr' in text.lower():
        return 'jalr'
    if 'late_adder' in text:
        return 'late_adder'
    if 'RegFilePlugin' in text:
        return 'register_file'
    return 'other_cpu_or_soc'


def timing(report):
    opener = gzip.open if report.suffix == '.gz' else open
    paths = []

    def consume(lines):
        s = ''.join(lines)
        if 'Path Group  : soc_clk_170' not in s or 'Path Type   : max (slow corner)' not in s:
            return
        if re.findall(r'^ Clock (\S+)', s, re.M)[:2] != ['soc_clk_170', 'soc_clk_170']:
            return
        slack = re.search(r'Slack \([^)]+\)\s+(-?[\d.]+)', s)
        delay = re.search(r'Logic: ([\d.]+)ns\([\d.]+%\), Route: ([\d.]+)ns\(([\d.]+)%\)', s)
        skew = re.search(r'Clock Skew\s*:\s*(-?[\d.]+)', s)
        if not slack or not delay:
            raise ValueError('unparsed CPU path')
        a = re.search(r'^Startpoint\s*:\s*(.+)', s, re.M)[1]
        b = re.search(r'^Endpoint\s*:\s*(.+)', s, re.M)[1]
        paths.append(dict(startpoint=a, endpoint=b, family=family(a+' '+b),
                          slack_ns=float(slack[1]), logic_ns=float(delay[1]),
                          route_ns=float(delay[2]), route_percent=float(delay[3]),
                          clock_skew_ns=float(skew[1])))

    block = []
    with opener(report, 'rt', errors='replace') as f:
        for line in f:
            if line.startswith('Startpoint'):
                consume(block)
                block = []
            block.append(line)
        consume(block)
    paths.sort(key=lambda x: x['slack_ns'])
    assert paths
    delta = 1000/170 - 1000/180
    return dict(report=str(report), report_file_sha256=sha(report),
                sampled_paths=len(paths), cpu_wns_ns=paths[0]['slack_ns'],
                target_period_reduction_ns=delta,
                sampled_paths_below_180_period_reduction=sum(p['slack_ns'] < delta for p in paths),
                families=dict(Counter(p['family'] for p in paths if p['slack_ns'] < delta)),
                worst_paths=paths[:10],
                scope='170 MHz report; frequency comparison is arithmetic only, not 180 MHz STA; family uses endpoint names')


def nextline(trace):
    rows = [{k: int(v,16) if k=='address' else int(v) for k,v in r.items()}
            for r in csv.DictReader(trace.open(newline=''))]
    timed = [r for r in rows if r['phase']==1]
    misses = [r for r in timed if r['miss']]
    edges = []
    for i, r in enumerate(misses):
        found = next(((j,x) for j,x in enumerate(misses[i+1:],i+1)
                      if x['address']==r['address']+32), None)
        if found:
            j,x = found
            edges.append(dict(source_seq=r['seq'],target_seq=x['seq'],miss_distance=j-i,
                              instruction_pair=r['port']==x['port']==0,
                              lead_after_response_cycles=x['request_cycle']-r['response_cycle']))
    # A deliberately narrow fixed-trace bound: a second full L2 transaction
    # starts after the source response and must finish before any next demand.
    next_request = {a['seq']:b['request_cycle'] for a,b in zip(timed,timed[1:])}
    by_seq = {r['seq']:r for r in timed}
    fits = {}
    for latency in (19,26):
        fits[str(latency)] = dict(
            target_time_only=sum(e['lead_after_response_cycles']>=latency for e in edges),
            before_next_any_demand=sum(next_request.get(e['source_seq'],-1)-by_seq[e['source_seq']]['response_cycle']>=latency for e in edges))
    return dict(trace=str(trace),trace_sha256=sha(trace),misses=len(misses),
                unique_lines=len({r['address'] for r in misses}),
                address_candidate_edges=len(edges),instruction_pair_edges=sum(e['instruction_pair'] for e in edges),
                median_lead_after_response_cycles=statistics.median(e['lead_after_response_cycles'] for e in edges),
                assumed_full_transaction_fit=fits,
                caveats=['Baseline timestamps are held fixed; earlier completions change demand timing.',
                         'Candidate edges are not achievable coverage: a successful prefetch removes a miss trigger.',
                         'No arbitration, occupancy, pollution, CPU backpressure or RTL prefetch was simulated.',
                         '19/26 cycles are assumed full transactions, not measured prefetch service times.'])


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--pnr-root',type=Path,required=True)
    ap.add_argument('--trace-root',type=Path,required=True)
    ap.add_argument('--output',type=Path,required=True)
    a=ap.parse_args()
    result=dict(timing={name:timing(a.pnr_root/name/'prj_tasks/pnr_1/report_timing/colorbar2hdmi_ddr_test.rtr')
                        for name in ('seed5-valid','seed7-map','seed9-map')},
                nextline={mode:nextline(a.trace_root/(mode+'_beat2')/'fill_trace.csv')
                          for mode in ('performance','validation')})
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
    print(json.dumps({k:{n:{x:y for x,y in v.items() if x not in ('worst_paths','caveats')} for n,v in d.items()} for k,d in result.items()},indent=2))


if __name__=='__main__':
    main()
