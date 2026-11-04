"""Bind a measured post/NPU endpoint into the unchanged canonical74 workload."""
import argparse
import json
import shutil
import subprocess
from pathlib import Path
from review_residual_exact import ROOT,read,save,sha
from run_bottom_up_chain_batch import windows_path,long_path
from p125_environment import contract,linux_path
from p125_execution_lease import serial_lease

OUT=ROOT/'analysis/POST_NPU_CLOSURE_20261027'
CURRENT=ROOT/'analysis/20261027_212711_FABRIC_MARGIN_FULL74_INPUT'
POST='bbl_npu_yolo_post_candidate.sv'

def prepare(kind):
    screen=OUT/('endpoint_'+kind);sr=read(screen/'RESULT.json');m=read(screen/'INPUT_MANIFEST.json')
    for n,h in m['files_sha256'].items():assert sha(screen/n)==h
    assert sr['capacity']['structural_INT8_lanes']==1024
    assert all(x['wns_ns']>=0 for x in sr['metrics']['setup']+sr['metrics']['hold'])
    assert next(x['wns_ns'] for x in sr['metrics']['setup'] if x['launch_clock']==x['capture_clock']=='npu_clk')>=1
    proof=read(OUT/kind/'directed/RESULT.json');assert proof['status']=='pass_cycle_exact'
    assert proof['candidate_sha256']==sha(screen/'rtl'/POST)
    parent=read(CURRENT/'REVIEW.json');prior=Path(parent['full74'])
    assert sha(prior)==parent['full74_sha256']
    out=OUT/('full74_'+kind);out.mkdir()
    sources={p.name:p for p in (screen/'rtl').glob('*.sv')};rows=[];changed=[];bound=[]
    for item in read(CURRENT/'INPUT_MANIFEST.json')['inputs']:
        row=dict(item);original=windows_path(row['path']);assert sha(original)==row['sha256']
        source=sources.get(original.name,original) if row['role']=='rtl' else original
        if row['role']=='rtl' and original.name in sources:bound.append(original.name)
        if sha(source)!=row['sha256']:assert row['role']=='rtl';changed.append(original.name)
        dest=out/row['role']/original.name;dest.parent.mkdir(exist_ok=True);assert not dest.exists()
        shutil.copyfile(long_path(source),long_path(dest))
        row.update(path=linux_path(dest),previous_sha256=row['sha256'],sha256=sha(dest),selected_from=str(source));rows.append(row)
    assert sorted(changed)==[POST] and set(bound)==set(sources)
    for p,name in [(screen/'RESULT.json','post_endpoint_screen.json'),(screen/'INPUT_MANIFEST.json','post_endpoint_manifest.json'),
                   (screen/'module.fdc','post_endpoint_constraints.fdc'),(OUT/kind/'directed/RESULT.json','post_directed.json'),
                   (Path(__file__),'run_post_npu_full74.py')]:
        dest=out/'provenance'/name;assert not dest.exists();shutil.copyfile(p,dest)
        rows.append(dict(path=linux_path(dest),role='provenance',sha256=sha(dest),original=str(p)))
    manifest=out/'INPUT_MANIFEST.json'
    save(manifest,dict(schema='p125.immutable_full74_batch.v1',variant='post_npu_'+kind,simulation_profiles=['nominal'],inputs=rows,
         changed_from_prior=changed,synthesized_RTL_bound=bound,endpoint_screen=str(screen),endpoint_result_sha256=sha(screen/'RESULT.json'),
         baseline_result=str(prior),baseline_result_sha256=sha(prior),baseline_manifest_sha256=sha(CURRENT/'INPUT_MANIFEST.json'),
         scope='One combinational post arithmetic change; exact synthesized endpoint RTL. Unchanged firmware/golden/DDR/ROM/workload.',promotion=False))
    return manifest

def review(manifest):
    m=read(manifest);screen=Path(m['endpoint_screen'])
    runs=[p for p in (ROOT/'results').glob('*_graph74_'+m['variant']+'/RESULT.json') if read(p).get('prepared_source_manifest_sha256')==sha(manifest)]
    assert len(runs)==1;rpath=runs[0];r=read(rpath)
    assert r['CPU74_nominal_function_pass'] and r['nominal_cycle_gate_pass'] and r['result']=='pass_nominal_only'
    prior=read(Path(m['baseline_result']));assert sha(Path(m['baseline_result']))==m['baseline_result_sha256']
    assert r['independent_oracles']==prior['independent_oracles'] and r['boot_sha256']==prior['boot_sha256']
    for x in r['runs']:assert x['exit_code']==0 and sha(rpath.parent/x['log'])==x['sha256']
    for x in m['inputs']:
        assert sha(windows_path(x['path']))==x['sha256']
        if x['role']!='provenance':assert r['source_sha256'][x['path']]==x['sha256']
        if x['role']=='rtl' and Path(x['path']).name in m['synthesized_RTL_bound']:
            assert sha(screen/'rtl'/Path(x['path']).name)==x['sha256']
    now,before=r['measurements'][0],prior['measurements'][0]
    assert now['operator_checkpoints']==before['operator_checkpoints']
    fields=['ops','conv','raw32','quant','activated','useful','peak','DDR_aw','DDR_b','DDR_ar','detections','verified_bytes','source_oracle_preloaded']
    assert all(now[k]==before[k] for k in fields) and now['cycles']==before['cycles']==5329783
    result=dict(status='pass_exact_endpoint_nominal',full74=str(rpath),full74_sha256=sha(rpath),manifest_sha256=sha(manifest),
         endpoint_result=str(screen/'RESULT.json'),endpoint_result_sha256=sha(screen/'RESULT.json'),
         measurements={k:now[k] for k in ['cycles','useful_utilization']+fields},changed_rtl=[POST],
         all74_checkpoints_identical=True,independent_oracles_identical=True,boot_image_identical=True,
         endpoint_sources_exact=True,cycles_delta=0,stress=False,route=False,promotion=False)
    save(manifest.parent/'REVIEW.json',result);print(json.dumps(result),flush=True)

def main():
    ap=argparse.ArgumentParser();ap.add_argument('--kind',required=True);ap.add_argument('--review-only',action='store_true');a=ap.parse_args()
    manifest=OUT/('full74_'+a.kind)/'INPUT_MANIFEST.json' if a.review_only else prepare(a.kind)
    if not a.review_only:
        with serial_lease(simulation=True):
            cmd=['wsl.exe','-d',contract()['wsl_distribution'],'--','python3',linux_path(ROOT/'tools/run_graph74_nominal_bottom_up.py'),'--input-manifest',linux_path(manifest)]
            save(manifest.parent/'LIVE.json',dict(phase='full74_compile_nominal',command=cmd))
            print('FULL74',manifest,flush=True)
            with (manifest.parent/'launcher.log').open('w') as log:rc=subprocess.run(cmd,stdout=log,stderr=subprocess.STDOUT,timeout=1800).returncode
            save(manifest.parent/'LAUNCH_RESULT.json',dict(exit_code=rc,command=cmd,log_sha256=sha(manifest.parent/'launcher.log')))
            assert rc==0
    review(manifest)

if __name__=='__main__':main()
