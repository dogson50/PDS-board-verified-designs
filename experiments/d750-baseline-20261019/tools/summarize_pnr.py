"""Stream a PDS timing report, retain all corner summaries and worst CPU paths."""
from pathlib import Path
import argparse, gzip, hashlib, json, re, shutil

def sha(p):
    h=hashlib.sha256()
    with p.open('rb') as f:
        for block in iter(lambda:f.read(1024*1024),b''):h.update(block)
    return h.hexdigest()

def summaries(text):
    result={};current=None
    for line in text.splitlines():
        m=re.match(r'(.+ Summary\((?:Slow|Fast) Corner\)):',line)
        if m:current=m[1];result[current]=[];continue
        if current:
            parts=line.split()
            if len(parts) in (5,6):
                try:
                    slack,total=float(parts[-4]),float(parts[-3])
                    failed,endpoints=int(parts[-2]),int(parts[-1])
                except ValueError:continue
                result[current].append(dict(clocks=parts[:-4],slack_ns=slack,
                                            total_negative_slack_ns=total,
                                            failing_endpoints=failed,total_endpoints=endpoints))
    return result

def summarize(run, expected_mhz=None):
    report=run/'prj_tasks/pnr_1/report_timing/colorbar2hdmi_ddr_test.rtr'
    header=[];block=[];paths=[];begun=False
    def add_path(lines):
        s=''.join(lines)
        if 'Path Group  : soc_clk_170' not in s or 'Path Type   : max (slow corner)' not in s:return
        # Recovery is also reported as max/slow. Keep only data setup paths.
        if not re.search(r'^ Setup time\s', s, re.M):return
        clocks=re.findall(r'^ Clock (\S+)',s,re.M)
        if clocks[:2]!=['soc_clk_170','soc_clk_170']:return
        m=re.search(r'Slack \([^)]+\)\s+(-?[\d.]+)',s)
        if not m:return
        delay=re.search(r'Logic: ([\d.]+)ns\([\d.]+%\), Route: ([\d.]+)ns\(([\d.]+)%\)',s)
        level=re.search(r'Logic Levels: (\d+)',s)
        paths.append(dict(slack_ns=float(m[1]),startpoint=lines[0].split(':',1)[1].strip(),
                          endpoint=lines[1].split(':',1)[1].strip(),logic_levels=int(level[1]) if level else None,
                          logic_ns=float(delay[1]) if delay else None,route_ns=float(delay[2]) if delay else None,
                          route_percent=float(delay[3]) if delay else None,text=s))
        paths.sort(key=lambda p:p['slack_ns']);del paths[10:]
    with report.open(errors='replace') as f:
        for line in f:
            if line.startswith('Startpoint'):
                if begun:add_path(block)
                begun=True;block=[]
            if begun:block.append(line)
            else:header.append(line)
        add_path(block)
    text=''.join(header);groups=summaries(text)
    performance = {}
    for m in re.finditer(r'^ (\S+)\s+([\d.]+) MHz\s+([\d.]+) MHz\s+([\d.]+)\s+([\d.]+)\s+(-?[\d.]+)\s*$', text, re.M):
        performance[m[1]] = dict(requested_mhz=float(m[2]), estimated_mhz=float(m[3]),
                                requested_period_ns=float(m[4]), estimated_period_ns=float(m[5]), slack_ns=float(m[6]))
    if expected_mhz is not None:
        actual = performance['soc_clk_170']['requested_mhz']
        if abs(actual - expected_mhz) > 0.001:
            raise ValueError(f'requested clock mismatch: expected {expected_mhz} MHz, report {actual} MHz')
    assert len(groups)==12 and all(groups.values()),list(groups)
    rows=[r for group in groups.values() for r in group]
    all_met=all(r['failing_endpoints']==0 and r['slack_ns']>=0 for r in rows)
    assert all_met==('Design Summary : All Constraints Met.' in text)
    result=dict(run=run.name,report_sha256=sha(report),all_constraints_met=all_met,
                performance=performance,
                summaries=groups,worst_cpu_paths=[{k:v for k,v in p.items() if k!='text'} for p in paths],
                path_scope='soc_clk_170 synchronous setup paths; may include SoC logic; recovery excluded',
                scope='PDS constrained paths, multi-corner; no board validation of new bitstream')
    result['min_setup_ns']=min(r['slack_ns'] for k,g in groups.items() if k.startswith('Setup') for r in g)
    result['min_hold_ns']=min(r['slack_ns'] for k,g in groups.items() if k.startswith('Hold') for r in g)
    bits=list((run/'prj_tasks/pnr_1/generate_bitstream').glob('*.sbit'))
    result['bitstreams']={p.name:sha(p) for p in bits}
    (run/'timing_summary.txt').write_text(text,encoding='utf-8')
    (run/'cpu_paths.txt').write_text('\n'.join(p['text'] for p in paths),encoding='utf-8')
    (run/'RESULT.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
    print(json.dumps({k:v for k,v in result.items() if k not in ('summaries','worst_cpu_paths')},indent=2))
    return result

if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('run',type=Path)
    ap.add_argument('--expected-mhz',type=float)
    args=ap.parse_args();summarize(args.run.resolve(), args.expected_mhz)
