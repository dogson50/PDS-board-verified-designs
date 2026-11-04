"""Freeze all measured Fabric RTL and run one exact-source nominal full74."""
import argparse
from datetime import datetime
from pathlib import Path
import shutil,subprocess,sys
from review_residual_exact import ROOT,read,save,sha
from run_bottom_up_chain_batch import windows_path,long_path
from p125_environment import contract,linux_path
from p125_execution_lease import serial_lease
from run_upsample_exact import execute
from run_sppf_stream_exact import parse_snr

A=ROOT/'analysis'
SCREEN=A/'20261027_211002_FABRIC_STORAGE_BOUNDARIES_GATHER_COUNT_RETIRE_READY'
CURRENT=A/'20261027_172335_RASTER320_FULL74_INPUT'
PRIOR=ROOT/'results/20261027_172404_graph74_bottom_up_raster320_integrated/RESULT.json'
VARIANT='bottom_up_fabric_margin_integrated'

def audit_screen():
    decision=read(SCREEN/'DECISION.json')
    assert decision['local_numeric_gates_pass'] and decision['resource_gates_pass']
    for name,h in read(SCREEN/'INPUT_MANIFEST.json')['sources'].items():assert sha(SCREEN/name)==h,name
    build=SCREEN/'fabric_candidate';manifest=read(build/'INPUT_MANIFEST.json');result=read(build/'RESULT.json')
    for name,h in manifest['files_sha256'].items():assert sha(build/name)==h,name
    assert sha(build/'INPUT_MANIFEST.json')==result['manifest_sha256']
    assert sha(Path(result['snr']))==result['snr_sha256']
    assert parse_snr(Path(result['snr']))==result['metrics']==decision['metrics']
    assert read(SCREEN/'DIRECTED_RESULT.json')['pass_all']
    assert sha(SCREEN/'DIRECTED_RESULT.json')==manifest['directed_sha256']
    for p in (SCREEN/'candidate/rtl').glob('*.sv'):assert sha(p)==sha(build/'rtl'/p.name)
    capacity=read(build/'MAPPED_CAPACITY_AUDIT.json')
    assert capacity['array_dual_INT8_APM']==512 and capacity['structural_INT8_lanes']==1024
    assert capacity['netlist_sha256']==result['netlist_sha256']
    assert sha(Path(result['snr']).with_name('p125_graph74_fabric_syn.vm'))==capacity['netlist_sha256']
    assert read(build/'CDC_BINDING_AUDIT.json')['constraint_sha256']==sha(build/'module.fdc')
    return decision

def prepare():
    audit_screen();prior=read(PRIOR)
    assert prior['CPU74_nominal_function_pass'] and prior['nominal_cycle_gate_pass']
    assert sha(CURRENT/'INPUT_MANIFEST.json')==prior['prepared_source_manifest_sha256']
    old=read(CURRENT/'INPUT_MANIFEST.json');sources={p.name:p for p in (SCREEN/'fabric_candidate/rtl').glob('*.sv')}
    out=A/(datetime.now().strftime('%Y%m%d_%H%M%S')+'_FABRIC_MARGIN_FULL74_INPUT');out.mkdir()
    rows=[];changed=[];bound=[]
    for item in old['inputs']:
        row=dict(item);original=windows_path(row['path']);assert sha(original)==row['sha256']
        source=sources.get(original.name,original) if row['role']=='rtl' else original
        if row['role']=='rtl' and original.name in sources:bound.append(original.name)
        if sha(source)!=row['sha256']:assert row['role']=='rtl';changed.append(original.name)
        dest=out/row['role']/original.name;dest.parent.mkdir(exist_ok=True);assert not dest.exists()
        shutil.copyfile(long_path(source),long_path(dest));assert sha(dest)==sha(source)
        row.update(path=linux_path(dest),previous_sha256=row['sha256'],sha256=sha(dest),selected_from=str(source));rows.append(row)
    assert set(bound)==set(sources) and len(bound)==44 and len(changed)==10
    for source,name in [(Path(__file__),'run_fabric_margin_full74.py'),(SCREEN/'DECISION.json','fabric_margin_screen_decision.json'),
        (SCREEN/'INPUT_MANIFEST.json','fabric_margin_screen_manifest.json'),(SCREEN/'DIRECTED_RESULT.json','fabric_margin_directed.json'),
        (SCREEN/'fabric_candidate/INPUT_MANIFEST.json','fabric_synthesis_manifest.json'),(SCREEN/'fabric_candidate/module.fdc','fabric_synth.fdc'),
        (SCREEN/'fabric_candidate/MAPPED_CAPACITY_AUDIT.json','fabric_capacity.json'),(SCREEN/'fabric_candidate/CDC_BINDING_AUDIT.json','fabric_cdc.json')]:
        dest=out/'provenance'/name;assert not dest.exists();shutil.copyfile(source,dest)
        rows.append(dict(path=linux_path(dest),original=str(source),role='provenance',sha256=sha(dest)))
    batch=dict(schema='p125.immutable_full74_batch.v1',variant=VARIANT,simulation_profiles=['nominal'],inputs=rows,
        changed_from_prior=sorted(changed),synthesized_RTL_bound=sorted(bound),baseline_input_manifest=str(CURRENT/'INPUT_MANIFEST.json'),
        baseline_manifest_sha256=sha(CURRENT/'INPUT_MANIFEST.json'),baseline_result=str(PRIOR),baseline_result_sha256=sha(PRIOR),
        fabric_screen=str(SCREEN),screen_decision_sha256=sha(SCREEN/'DECISION.json'),
        constraint_sha256=sha(SCREEN/'fabric_candidate/module.fdc'),
        scope='All44 measured Fabric RTL files on the accepted109-RTL integrated CPU/NPU workload. Firmware, Golden, DDR, testbench, ROM and workload unchanged.',
        authorization='User: run full74 and promote this combination if simulation passes.',goal_complete=False)
    save(out/'INPUT_MANIFEST.json',batch);return out/'INPUT_MANIFEST.json'

def review(manifest):
    audit_screen();batch=read(manifest)
    assert batch['screen_decision_sha256']==sha(SCREEN/'DECISION.json')
    candidates=[p for p in (ROOT/'results').glob('*_graph74_'+VARIANT+'/RESULT.json') if read(p).get('prepared_source_manifest_sha256')==sha(manifest)]
    assert len(candidates)==1;candidates=candidates[0];result=read(candidates)
    assert result['result']=='pass_nominal_only' and result['CPU74_nominal_function_pass'] and result['nominal_cycle_gate_pass']
    assert result['simulation_profiles']==['nominal'] and len(result['measurements'])==1
    for run in result['runs']:assert run['exit_code']==0 and sha(candidates.parent/run['log'])==run['sha256']
    cmd=next(x['command'] for x in result['runs'] if x['stage']=='compile0')
    assert {x for x in cmd if Path(x).suffix in ('.sv','.v')}=={r['path'] for r in batch['inputs'] if r['role']=='rtl'}
    old={(x['role'],Path(x['path']).name):x['sha256'] for x in read(CURRENT/'INPUT_MANIFEST.json')['inputs']};changed=[]
    for row in batch['inputs']:
        p=windows_path(row['path']);assert sha(p)==row['sha256']
        if row['role']=='provenance':continue
        assert result['source_sha256'][row['path']]==row['sha256']
        if row['sha256']!=old[(row['role'],p.name)]:assert row['role']=='rtl';changed.append(p.name)
        if row['role']=='rtl' and p.name in batch['synthesized_RTL_bound']:assert sha(p)==sha(SCREEN/'fabric_candidate/rtl'/p.name)
    assert sorted(changed)==batch['changed_from_prior']
    for name,h in result['source_sha256'].items():assert sha(long_path(candidates.parent/'source'/windows_path(name).relative_to(ROOT)))==h
    assert sha(candidates.parent/'firmware.elf')==result['firmware_sha256']
    assert sha(candidates.parent/'firmware.memh')==result['boot_sha256']
    assert sha(PRIOR)==batch['baseline_result_sha256'];prior=read(PRIOR)
    assert result['independent_oracles']==prior['independent_oracles']
    assert result['boot_sha256']==prior['boot_sha256']
    now,before=result['measurements'][0],prior['measurements'][0]
    assert now['operator_checkpoints']==before['operator_checkpoints']
    fields=['ops','conv','raw32','quant','activated','useful','peak','DDR_aw','DDR_b','DDR_ar','detections','verified_bytes','source_oracle_preloaded']
    assert all(now[k]==before[k] for k in fields)
    assert now['cycles']<=before['cycles']==5329783
    r=dict(status='pass_exact_fabric_margin_combination_nominal',input_manifest=str(manifest),input_manifest_sha256=sha(manifest),
        full74=str(candidates),full74_sha256=sha(candidates),measurements={k:now[k] for k in ['cycles','useful_utilization']+fields},
        cycle_delta=now['cycles']-before['cycles'],changed_rtl=changed,all74_checkpoints_identical=True,independent_oracles_identical=True,
        boot_image_identical=True,synthesized_RTL_all44_exact=True,fabric_screen=str(SCREEN),
        source_files_sha256={Path(x['path']).name:x['sha256'] for x in batch['inputs'] if x['role']=='rtl'},
        stress='not_run',route='not_run',whole_NPU_timing_qualified=False,promotion=False,
        capacity_registration='Live research candidate remains unregistered in MCP. Mapped array512 dual-INT8 APM and fresh integrated peak1024/all74 output checks recorded separately.',
        next='Promote the exact Fabric combination and bind it into CPU endpoint; endpoint/top timing remains pending.')
    save(manifest.parent/'REVIEW.json',r);save(manifest.parent/'LIVE.json',dict(phase='full74_pass_promotion_pending',review=str(manifest.parent/'REVIEW.json')))
    print('REVIEW',manifest.parent/'REVIEW.json',flush=True);print(r['measurements'],flush=True);return r

def main(args):
    if args.review_manifest:return review(args.review_manifest.resolve())
    manifest=prepare();print('INPUT_MANIFEST',manifest,flush=True)
    live=read(ROOT/'AUTONOMOUS_PPA_LIVE.json');live.update(updated_at=datetime.now().astimezone().isoformat(),in_flight_candidate=str(manifest.parent),
        current_phase='fabric_margin_full74_nominal_preflight',current_experiment=str(manifest.parent),latest_event='User authorized exact44-RTL Fabric full74 nominal and promotion on PASS.')
    save(ROOT/'AUTONOMOUS_PPA_LIVE.json',live)
    try:
        with serial_lease(simulation=True):
            pre=execute([sys.executable,ROOT/'tools/check_p125_environment.py'],manifest.parent,manifest.parent/'environment.json')
            save(manifest.parent/'PREFLIGHT_RESULT.json',pre)
            assert pre['exit_code']==0 and read(manifest.parent/'environment.json')['pass']
            cmd=['wsl.exe','-d',contract()['wsl_distribution'],'--','python3',linux_path(ROOT/'tools/run_graph74_nominal_bottom_up.py'),'--input-manifest',linux_path(manifest)]
            save(manifest.parent/'LIVE.json',dict(phase='full74_compile_and_nominal',command=cmd));print('FULL74_START',flush=True)
            with (manifest.parent/'launcher.log').open('w',encoding='utf-8') as log:rc=subprocess.run(cmd,stdout=log,stderr=subprocess.STDOUT,timeout=1800).returncode
            save(manifest.parent/'LAUNCH_RESULT.json',dict(exit_code=rc,command=cmd,log='launcher.log',sha256=sha(manifest.parent/'launcher.log')))
            assert rc==0
        review(manifest)
    except Exception as exc:
        save(manifest.parent/'FAILURE.json',dict(error=repr(exc)));raise

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--review-manifest',type=Path);main(p.parse_args())
