"""Gate this candidate on fresh slow/fast PDS setup/hold/recovery/removal/MPW/skew."""
from pathlib import Path
import argparse,hashlib,json,xml.etree.ElementTree as ET
R=Path(__file__).resolve().parents[1]

def check(not_before=0):
    p=R/'project/prj_tasks/pnr_1/report_timing/report_db'
    result=dict(passed=True,sections={},report_hashes={},not_before=not_before,
        coverage='Inherited D750 clock/SD/DDR constraints; LCD is asynchronous software-strobed GPIO; external LCD IO delays are not STA-qualified.')
    for corner in ('slow','fast'):
        for kind in ('setup','hold','recovery','removal','mpw','skew'):
            name=f'report_timing_{corner}_{kind}';path=p/(name+'.db')
            rows=[[d.text for d in row.findall('data')] for row in ET.parse(path).find('table').findall('row')]
            slacks=[float(row[-4]) for row in rows];tns=sum(float(row[-3]) for row in rows);failures=sum(int(row[-2]) for row in rows)
            fresh=path.stat().st_mtime>=not_before
            passed=bool(rows) and min(slacks)>=0 and tns==0 and failures==0 and fresh
            result['sections'][name]=dict(passed=passed,min_slack_ns=min(slacks,default=None),tns_ns=tns,
                failing_endpoints=failures,fresh=fresh,rows=rows)
            result['report_hashes'][path.relative_to(R).as_posix()]=hashlib.sha256(path.read_bytes()).hexdigest()
            result['passed'] &= passed
            print(name,min(slacks,default=None),'PASS' if passed else 'FAIL')
    return result

if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('--not-before',type=float,default=0);ap.add_argument('--output',type=Path,required=True);a=ap.parse_args()
    result=check(a.not_before);a.output.write_text(json.dumps(result,indent=2));raise SystemExit(0 if result['passed'] else 1)
