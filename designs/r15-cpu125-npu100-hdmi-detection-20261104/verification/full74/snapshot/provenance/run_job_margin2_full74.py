"""One exact-source nominal full74 for a timing-passed Job margin2 candidate."""
import argparse
from datetime import datetime
from pathlib import Path
import shutil
import subprocess
import sys
from review_residual_exact import ROOT, read, save, sha
from run_bottom_up_chain_batch import windows_path, long_path
from p125_environment import linux_path
from run_sppf_stream_exact import parse_snr

A=ROOT/'analysis'
PRIOR=A/'P125_MARGIN2_FULL74_REVIEW_20261027.json'


def audit(screen):
    r=read(screen/'RESULT.json');m=read(screen/'INPUT_MANIFEST.json')
    assert r['timing_pass'] and r['directed']['pass']
    assert r['source_sha256']==sha(screen/'rtl/p125_graph74_job.sv')
    assert r['manifest_sha256']==sha(screen/'INPUT_MANIFEST.json')
    for name,h in m['files_sha256'].items():assert sha(screen/name)==h
    assert sha(Path(r['snr']))==r['snr_sha256'] and parse_snr(Path(r['snr']))==r['metrics']
    assert r['pds']['exit_code']==0 and sha(screen/r['pds']['log'])==r['pds']['sha256']
    assert sha(screen/'FUNCTION_RESULT.json')==r['directed_sha256']
    for stage in ('compile','run'):
        s=r['directed'][stage];assert s['exit_code']==0 and sha(screen/s['log'])==s['sha256']
    return r,m


def prepare(screen):
    local,screen_manifest=audit(screen)
    prior=read(PRIOR);oldmanifest=Path(prior['input_manifest']);oldinput=oldmanifest.parent
    assert sha(oldmanifest)==prior['input_manifest_sha256']
    assert sha(Path(prior['full74']))==prior['full74_sha256']
    assert screen_manifest['full74_input_manifest_sha256']==sha(oldmanifest)
    for name,h in local['source_files_sha256'].items():
        assert sha(screen/'rtl'/name)==h
        if name!='p125_graph74_job.sv':assert h==sha(oldinput/'rtl'/name)
    assert sha(screen/'silu.mem')==sha(ROOT/'data/silu.mem')
    out=A/(datetime.now().strftime('%Y%m%d_%H%M%S')+'_JOB_MARGIN2_FULL74_INPUT');out.mkdir()
    batch=read(oldmanifest)
    for row in batch['inputs']:
        source=windows_path(row['path']);assert sha(source)==row['sha256']
        original_name=source.name
        if row['role']=='rtl' and source.name=='p125_graph74_job.sv':source=screen/'rtl'/source.name
        dest=out/row['role']/original_name;dest.parent.mkdir(exist_ok=True);assert not dest.exists()
        shutil.copyfile(long_path(source),long_path(dest));assert sha(dest)==sha(source)
        row.update(path=linux_path(dest),previous_sha256=row['sha256'],sha256=sha(dest))
    for src,name in [(screen/'RESULT.json','job_margin2_screen.json'),(screen/'INPUT_MANIFEST.json','job_margin2_screen_manifest.json'),
                     (screen/'FUNCTION_RESULT.json','job_margin2_directed.json'),(Path(__file__),'run_job_margin2_full74.py')]:
        dest=out/'provenance'/name;assert not dest.exists();shutil.copyfile(src,dest)
        batch['inputs'].append(dict(path=linux_path(dest),sha256=sha(dest),role='provenance',original=str(src)))
    batch.update(variant='bottom_up_job_margin2_'+screen_manifest['mode'],simulation_profiles=['nominal'],changed_from_prior=['p125_graph74_job.sv'],
                 baseline_input_manifest=str(oldmanifest),baseline_manifest_sha256=sha(oldmanifest),baseline_result=prior['full74'],baseline_result_sha256=prior['full74_sha256'],
                 local_screen=str(screen),local_screen_sha256=sha(screen/'RESULT.json'),scope='Changed Job only, all promoted margin2 children unchanged; nominal full74 only')
    save(out/'INPUT_MANIFEST.json',batch)
    return out/'INPUT_MANIFEST.json'


def review(manifest):
    batch=read(manifest);screen=Path(batch['local_screen']);local,_=audit(screen)
    assert sha(screen/'RESULT.json')==batch['local_screen_sha256']
    found=[p for p in (ROOT/'results').glob('*_graph74_'+batch['variant']+'/RESULT.json') if read(p).get('prepared_source_manifest_sha256')==sha(manifest)]
    assert len(found)==1
    path=found[0];r=read(path);priorpath=Path(batch['baseline_result']);prior=read(priorpath)
    assert sha(priorpath)==batch['baseline_result_sha256']
    assert r['result']=='pass_nominal_only' and r['CPU74_nominal_function_pass'] and r['nominal_cycle_gate_pass']
    assert r['simulation_profiles']==['nominal'] and len(r['measurements'])==1
    for run in r['runs']:assert run['exit_code']==0 and sha(path.parent/run['log'])==run['sha256']
    command=next(x['command'] for x in r['runs'] if x['stage']=='compile0')
    assert {x for x in command if Path(x).suffix in ('.v','.sv')}=={x['path'] for x in batch['inputs'] if x['role']=='rtl'}
    oldmanifest=Path(batch['baseline_input_manifest']);assert sha(oldmanifest)==batch['baseline_manifest_sha256']
    old={(x['role'],Path(x['path']).name):x['sha256'] for x in read(oldmanifest)['inputs']}
    changed=[]
    for row in batch['inputs']:
        source=windows_path(row['path']);assert sha(source)==row['sha256']
        if row['role']=='provenance':continue
        assert r['source_sha256'][row['path']]==row['sha256']
        if row['sha256']!=old[(row['role'],source.name)]:changed.append((row['role'],source.name))
    assert changed==[('rtl','p125_graph74_job.sv')]
    for value,h in r['source_sha256'].items():
        assert sha(long_path(path.parent/'source'/windows_path(value).relative_to(ROOT)))==h
    assert sha(path.parent/'firmware.elf')==r['firmware_sha256']
    assert sha(path.parent/'firmware.memh')==r['boot_sha256']
    assert r['independent_oracles']==prior['independent_oracles']
    now,before=r['measurements'][0],prior['measurements'][0]
    assert now['operator_checkpoints']==before['operator_checkpoints']
    fields=['ops','conv','raw32','quant','activated','useful','peak','DDR_aw','DDR_b','DDR_ar','detections','verified_bytes','source_oracle_preloaded']
    assert all(now[k]==before[k] for k in fields) and now['cycles']<=before['cycles']==5329783
    result=dict(status='pass_job_local_timing_and_exact_nominal_full74',input_manifest=str(manifest),input_manifest_sha256=sha(manifest),
                full74=str(path),full74_sha256=sha(path),local_screen=str(screen/'RESULT.json'),local_screen_sha256=sha(screen/'RESULT.json'),
                source_sha256=local['source_sha256'],source_files_sha256=local['source_files_sha256'],metrics=local['metrics'],
                all74_checkpoints_identical=True,independent_oracles_identical=True,changed_rtl=['p125_graph74_job.sv'],
                measurements={k:now[k] for k in ['cycles']+fields},cycle_delta=now['cycles']-before['cycles'],
                stress='not_run',route='not_run',whole_NPU_qualified=False,residual_standalone_parent_refresh='pending')
    save(manifest.parent/'REVIEW.json',result)
    print(manifest.parent/'REVIEW.json',flush=True)
    return result


if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('--screen',type=Path);ap.add_argument('--review-manifest',type=Path);args=ap.parse_args()
    if args.review_manifest:review(args.review_manifest.resolve())
    else:
        manifest=prepare(args.screen.resolve());print(manifest,flush=True)
        rc=subprocess.run([sys.executable,str(ROOT/'tools/run_bottom_up_chain_batch.py'),'--input-manifest',str(manifest)]).returncode
        if rc:raise SystemExit(rc)
        review(manifest)
