"""Archive a completed candidate build without the generated PDS work database."""
from pathlib import Path
import argparse
import datetime
import gzip
import hashlib
import json
import shutil

ap=argparse.ArgumentParser()
ap.add_argument('build')
ap.add_argument('--prefix',required=True)
ap.add_argument('--select',action='store_true')
args=ap.parse_args()
root=Path(__file__).resolve().parents[1]
evidence=root/'evidence/build'
build=root/'project'/args.build/'prj_tasks/pnr_1'
out=evidence/args.prefix
out.mkdir(exist_ok=True)
bits=list(build.rglob('*.sbit'))
assert len(bits)==1, bits
bit=bits[0]
shutil.copy2(str(bit),str(out/bit.name))
for p in build.rglob('*.db'):
    if p.parent.name=='report_db' and '_path_' not in p.name and p.name.startswith(
        ('report_timing_','route_opt_resource','check_timing','exception_report','report_clock_interaction')):
        with p.open('rb') as src,gzip.open(str(out/(p.name+'.gz')),'wb') as dst:
            shutil.copyfileobj(src,dst)
for p in (build/'report_timing').glob('*.rtr'):
    with p.open('rb') as src,gzip.open(str(out/(p.name+'.gz')),'wb') as dst:
        shutil.copyfileobj(src,dst)
manifest=evidence/(args.prefix+'_INPUTS_SHA256.json')
inputs=json.loads(manifest.read_text(encoding='utf-8-sig'))
changed=[]
for record in inputs['files']:
    if record['path'].startswith(('project/snapshot/source/','project/snapshot/ipcore/','constraints/','project/pds/')):
        p=root/record['path']
        if hashlib.sha256(p.read_bytes()).hexdigest()!=record['sha256']:
            changed.append(record['path'])
digest=hashlib.sha256(bit.read_bytes()).hexdigest()
assessment=evidence/(args.prefix+'_acceptance.json')
timing_status=(json.loads(assessment.read_text(encoding='utf-8'))['timing_status']
               if assessment.exists() else 'UNASSESSED')
meta={'build':args.build,'archived_utc':datetime.datetime.utcnow().isoformat()+'Z',
      'bitstream':bit.name,'bytes':bit.stat().st_size,'sha256':digest,
      'input_manifest':manifest.name,'current_design_changed_since_build':changed,
      'timing_status':timing_status,'timing_assessment':assessment.name,
      'board_acceptance':'PENDING','release_status':'CANDIDATE_UNVERIFIED'}
(out/'artifact.json').write_text(json.dumps(meta,indent=2),encoding='utf-8')
(out/(bit.name+'.sha256')).write_text(digest+'  '+bit.name+'\n',encoding='ascii')
if args.select:
    assert not changed, 'Refusing to select bitstream that differs from current design inputs'
    destination=evidence/'c09_b044_integrated_candidate.sbit'
    shutil.copy2(str(bit),str(destination))
    (evidence/'candidate_bitstream.sha256').write_text(digest+'  '+destination.name+'\n',encoding='ascii')
    (evidence/'selected_build.json').write_text(json.dumps(meta,indent=2),encoding='utf-8')
print(json.dumps(meta,indent=2))
