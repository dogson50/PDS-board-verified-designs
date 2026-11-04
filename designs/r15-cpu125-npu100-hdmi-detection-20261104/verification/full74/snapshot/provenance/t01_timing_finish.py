"""Freeze the locally verified T01 combination and run the accepted200+video74 gate."""
import argparse,json,os,re,shutil,subprocess,sys
from pathlib import Path
import dma_qos_optimize as q
import s46_timing_candidates as c
sys.path.insert(0,str(q.P125/'tools'))
from p125_environment import contract
from p125_execution_lease import serial_lease

OUT=q.ROUND/'T01_S46_TIMING_R1'
BASE=q.P125/'analysis/RESOURCE_S46_WINDOW3_R1'
DEST=q.P125/'analysis/RESOURCE_T01_S46_TIMING_R1'
READER='count_flags_grant'


def prepare(dma):
    assert os.name=='nt' and not DEST.exists()
    for mod,v in [('reader',READER),('dma',dma)]:
        d,m=c.verify(mod,v);f=q.read(d/'FUNCTION_RESULT.json');r=q.read(d/'RESULT.json')
        assert f['passed'] and f['source_sha256']==q.sha(d/'rtl'/c.MAIN[mod])
        assert all(x['wns_ns']>=0 for kind in ['setup','hold'] for x in r['metrics'][kind])
    replacements={'p125_unified_tagged_read_engine.sv':c.BUILD/'reader'/READER/'rtl/p125_unified_tagged_read_engine.sv'}
    d=c.BUILD/'dma'/dma
    baseline=q.read(c.BUILD/'dma/baseline/INPUT_MANIFEST.json')['source_binding']
    for p in (d/'rtl').iterdir():
        if q.sha(p)!=baseline[p.name]:replacements[p.name]=p
    DEST.mkdir();old=q.read(BASE/'INPUT_MANIFEST.json');rows=[];changes=[]
    for entry in old['inputs']:
        source=q.windows_path(entry['path']);assert q.sha(source)==entry['sha256']
        target=DEST/entry['role']/source.name;target.parent.mkdir(exist_ok=True)
        replacement=replacements.get(source.name,source) if entry['role']=='rtl' else source
        shutil.copyfile(replacement,target)
        if q.sha(target)!=entry['sha256']:changes.append(dict(name=source.name,sha256=q.sha(target),before=entry['sha256'],selected_from=str(replacement)))
        rows.append(dict(entry,path=q.linux_path(target),sha256=q.sha(target),previous_sha256=entry['sha256']))
    assert {x['name'] for x in changes}==set(replacements)
    runner=(BASE/'runner.py').read_text()
    runner=q.one(runner,'"m[\'cycle_gate_pass\']=m[\'useful_utilization\']>=0.80"','"m[\'cycle_gate_pass\']=m[\'cycles\']<=6123492"')
    runner=q.one(runner,'"\'-j\',\'2\'"','"\'-j\',\'4\'"')
    runner=q.one(runner,'"os.sched_setaffinity(0,sorted(os.sched_getaffinity(0))[:2])"','"os.sched_setaffinity(0,sorted(os.sched_getaffinity(0))[:4])"')
    (DEST/'runner.py').write_text(runner,encoding='utf-8')
    f=DEST/'provenance/t01_timing_finish.py';shutil.copyfile(__file__,f)
    rows.append(dict(role='provenance',path=q.linux_path(f),sha256=q.sha(f)))
    q.save(DEST/'INPUT_MANIFEST.json',dict(old,variant='resource_t01_s46_timing_r1',inputs=rows,runner_sha256=q.sha(DEST/'runner.py'),
        parent_manifest_sha256=q.sha(BASE/'INPUT_MANIFEST.json'),changed_from_S46=changes,
        timing_candidates=dict(reader=READER,dma=dma),performance_cycles_max=6123492,
        performance_gate='User-selected S46 same-workload NPU-cycle nonregression, not historical80% gate.',
        same_firmware_model_clocks_oracles=True,simulation_compile_threads=4,promoted=False,selected_changed=False))
    q.save(OUT/'COMBINED_INPUT.json',dict(path=str(DEST),manifest_sha256=q.sha(DEST/'INPUT_MANIFEST.json'),changes=changes,reader=READER,dma=dma,promoted=False))
    print(dict(prepared_full74=str(DEST),changes=changes),flush=True)


def run_full():
    manifest=DEST/'INPUT_MANIFEST.json';m=q.read(manifest)
    assert q.sha(DEST/'runner.py')==m['runner_sha256']
    for entry in m['inputs']:assert q.sha(q.windows_path(entry['path']))==entry['sha256']
    assert not (OUT/'FULL74_LAUNCH.json').exists()
    q.save(q.ROUND/'LIVE.json',dict(timestamp=q.now(),stage='T01_combined_full74_app200_video',active_eda=True,threads=4,promoted=False))
    try:
        with serial_lease(simulation=True):
            launch=c.run(['wsl.exe','-d',contract()['wsl_distribution'],'--','python3',q.linux_path(DEST/'runner.py'),'--input-manifest',q.linux_path(manifest)],DEST,DEST/'launcher.log',timeout=5400)
        q.save(OUT/'FULL74_LAUNCH.json',launch)
        assert launch['exit_code']==0,(DEST/'launcher.log').read_text(errors='replace')[-7000:]
        review()
    finally:q.save(q.ROUND/'LIVE.json',dict(timestamp=q.now(),stage='T01_combined_review',active_eda=False,promoted=False))


def review():
    manifest=DEST/'INPUT_MANIFEST.json';m=q.read(manifest);digest=q.sha(manifest)
    found=[p for p in (q.P125/'results').glob('*_graph74_resource_t01_s46_timing_r1/RESULT.json') if q.read(p).get('prepared_source_manifest_sha256')==digest]
    assert len(found)==1,found
    p=found[0];r=q.read(p);v=r['measurements'][0]
    assert r['CPU74_nominal_function_pass'] and r['application_mhz']==200 and r['cpu_mhz']==125 and r['npu_mhz']==100
    assert v['cycles']<=6123492,v
    assert v['cycle_gate_pass']
    for entry in m['inputs']:
        assert q.sha(q.windows_path(entry['path']))==entry['sha256']
        if entry['role']!='provenance':assert r['source_sha256'][entry['path']]==entry['sha256']
    for row in r['runs']:assert row['exit_code']==0 and q.sha(p.parent/row['log'])==row['sha256']
    review=dict(timestamp=q.now(),passed=True,result=str(p),result_sha256=q.sha(p),manifest_sha256=digest,
        measured_cycles=v['cycles'],baseline_cycles=6123492,saved_cycles=6123492-v['cycles'],
        exact_performance_nonregression=True,measurements=v,application_mhz=200,video=True,
        same_selected_source_hashes=True,CPU_core_unchanged=True,physical=False,promoted=False)
    q.save(OUT/'FULL74_REVIEW.json',review);print(json.dumps(review,ensure_ascii=False),flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('action',choices=['prepare','run_full','review']);p.add_argument('--dma',default='rrsuffix_meta_cdc_r3');a=p.parse_args()
    if a.action=='prepare':prepare(a.dma)
    else:globals()[a.action]()
