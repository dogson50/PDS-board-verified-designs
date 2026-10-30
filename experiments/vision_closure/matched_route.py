"""One bounded Route: qualified new IRQ netlist, exact SCF, existing placement."""
import importlib.util
import argparse
from pathlib import Path
import re
import shutil
import subprocess
import time
import run as c
import implementation as imp
import scf_entry as se

BUDGET=1800
SAMPLE=300


def main(stage='route'):
    imp.gate();imp.no_other_heavy()
    folder=se.FOLDER
    optimize=stage=='route_optimize'
    record_name='MATCHED_HOLD_OPTIMIZE' if optimize else 'MATCHED_ROUTE'
    budget=1200 if optimize else BUDGET
    if (folder/(record_name+'.json')).exists():raise RuntimeError('single physical stage only')
    if optimize:
        if c.read(c.EVIDENCE/'MATCHED_ROUTE.json')['status']!='PASS_ROUTE_ONLY_STA_PENDING':
            raise RuntimeError('actual matching Route required')
        if c.read(c.EVIDENCE/'MATCHED_ROUTE_CORRECTED_STA_STEP.json')['status']!='REPORT_COMPLETE':
            raise RuntimeError('actual corrected pre-optimization STA required')
    mapped=c.read(c.EVIDENCE/'SCF_EXACT_ALIAS_MAP.json')
    if mapped['status']!='MAP_COMPLETE_PENDING_CONSTRAINT_AUDIT':raise RuntimeError('SCF Map incomplete')
    ccr=folder/'prj_tasks/pnr_1/device_map/constraint_check.ccr'
    if 'Found 0 error(s), 0 critical warning(s), 0 warning(s), out of 96 constraint(s)' not in ccr.read_text():
        raise RuntimeError('exact endpoint constraints not clean')
    placed=imp.OUT/('prj_tasks/pnr_1/place_route/'+c.TOP+'_plc.adf')
    source=c.read(imp.OUT/'RESULT.json')
    protected=dict(mapped['protected_unchanged'])
    protected[mapped['map_adf']['path']]=mapped['map_adf']['sha256']
    scf=folder/'constraints/closure_synth_alias.scf'
    protected[str(scf)]=mapped['scf_sha256']
    route_input=folder/('prj_tasks/pnr_1/place_route/'+c.TOP+'_route.adf')
    if optimize:protected[str(route_input)]=c.sha(route_input)
    for path,digest in protected.items():
        if c.sha(path)!=digest:raise RuntimeError('qualified input changed '+path)
    # Use the documented external placement input, never forge a Place task state.
    script=folder/('matched_'+stage+'.tcl')
    script.write_text('open_project {'+se.PROJECT.as_posix()+'}\nset_option max_threads 16\n'+
        ('set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 100 fix_hold_violation_threshold_for_clk_tree 50} [get_actions route_optimize -of_objects [get_tasks pnr_1]]\n'+
         'route_optimize -force_to_run -input_db_file {'+route_input.as_posix()+'}\n' if optimize else
         'route -force_to_run -input_db_file {'+Path(mapped['map_adf']['path']).as_posix()+'} -input_place_db_file {'+placed.as_posix()+'}\n')+
        'save_project\nputs "CLOSURE_MATCHED_ROUTE_FLOW_COMPLETE"\nexit\n')
    row={'status':'RUNNING_SINGLE_'+stage.upper(),'budget_seconds':budget,'sample_seconds':SAMPLE,
        'resources':source['resources'],'source_commit':source['source_commit'],'protected_inputs':protected,
        'scf_constraint_count':96,'scf_ccr_sha256':c.sha(ccr),'script_sha256':c.sha(script),
        'placement':'Existing new-IRQ Seed5/decon1 placement; same synthesized netlist, new timing-only Device Map. Router must validate external Place input compatibility.',
        'original_place_sha256':c.sha(placed),'observations':[],
        'stop_rule':str(budget//60)+'min, unrecoverable tool error, or two 5min stagnant intervals with >1000 unrouted; preserve logs then interrupt verified isolated worker only',
        'scope':'Matched IRQ RTL physical stage only; true slow-fast STA/IO signoff separate. Hold repair acts on embedded tool timing; precise validated CDC boundaries are reapplied in the final STA session, not assumed persisted.'}
    def persist():
        c.write(folder/(record_name+'.json'),row);c.write(c.EVIDENCE/(record_name+'.json'),row)
    spec=importlib.util.spec_from_file_location('native_route_monitor',c.REPO/'experiments/vision_native/route.py')
    monitor=importlib.util.module_from_spec(spec);spec.loader.exec_module(monitor)
    monitor.OUT=folder
    query='(Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory'
    free=int(subprocess.check_output(['powershell','-NoProfile','-Command',query],text=True).strip())
    row['free_memory_kib_before']=free
    if free<8*1024*1024:raise RuntimeError('less than 8GiB free; Route not launched')
    log_path=folder/('matched_'+stage+'.log');started=time.monotonic();next_sample=SAMPLE
    with log_path.open('wb') as stream:
        process=subprocess.Popen([c.PDS,'-file',str(script)],cwd=folder,stdout=stream,stderr=subprocess.STDOUT)
        row['pid']=process.pid;persist()
        while process.poll() is None:
            elapsed=time.monotonic()-started
            if elapsed>=next_sample:
                row['observations'].append(monitor.sample(elapsed));persist();next_sample+=SAMPLE
            log=log_path.read_text(errors='replace')
            reason=None
            points=[p['progress'] for p in row['observations'][-3:]]
            if len(points)==3 and all(points) and points[-1]['unrouted']>1000:
                if all(all((a[k]-b[k])/max(1,a[k])<.01 for k in ['unrouted','overused']) for a,b in zip(points,points[1:])):
                    reason='TWO_STAGNANT_5MIN_INTERVALS'
            if elapsed>=budget:reason='HARD_STAGE_BUDGET'
            if re.search(r'(?m)^E:.*(?:Route-|Fatal|out of memory)',log,re.I):reason='UNRECOVERABLE_TOOL_ERROR'
            if reason and not row.get('stop_reason'):
                row.update(stop_reason=reason,stop_elapsed_seconds=round(elapsed,3))
                snapshot=folder/('matched_'+stage+'_before_stop');snapshot.mkdir()
                for path in [log_path,folder/'prj_tasks/pnr_1/place_route/run_route.log',se.PROJECT]:
                    if path.exists():shutil.copy2(path,snapshot/path.name)
                membership='Get-CimInstance Win32_Process | Where-Object { $_.ParentProcessId -eq %d -and $_.Name -eq \'pds_shell.exe\' } | Select-Object -ExpandProperty ProcessId'%process.pid
                children=subprocess.check_output(['powershell','-NoProfile','-Command',membership],text=True).split()
                if len(children)==1 and children[0]!='63304':
                    interrupt=subprocess.run(['powershell','-NoProfile','-File',str(c.REPO/'experiments/vision_native/interrupt_route.ps1'),'-TargetPid',children[0]],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=30)
                    row['interrupt']={'worker':int(children[0]),'exit_code':interrupt.returncode,'output':interrupt.stdout.decode(errors='replace')}
                else:row['interrupt']={'error':'No unambiguous isolated worker; no signal sent'}
                persist()
            time.sleep(5)
    row.update(seconds=round(time.monotonic()-started,3),exit_code=process.returncode)
    row['observations'].append(monitor.sample(row['seconds']))
    log=log_path.read_text(errors='replace')
    route_log=folder/('prj_tasks/pnr_1/place_route/run_'+stage+'.log')
    text=route_log.read_text(errors='replace') if route_log.exists() else ''
    route_adf=folder/('prj_tasks/pnr_1/place_route/'+c.TOP+('_pnr' if optimize else '_route')+'.adf')
    counts=re.findall(r'Unrouted general nets.*?:\s*(\d+)\(overused:\s*(\d+)\)',text)
    row['final_unrouted_overused']=list(map(int,counts[-1])) if counts else None
    row['unexpected_synthesis_or_place']=bool(re.search(r'Executing\s*:\s*(compile|synthesize|place)\s',log))
    row['status']='PASS_ROUTE_ONLY_STA_PENDING' if process.returncode==0 and 'CLOSURE_MATCHED_ROUTE_FLOW_COMPLETE' in log and route_adf.exists() and not re.search(r'(?m)^E:',log) and row['final_unrouted_overused']==[0,0] and not row['unexpected_synthesis_or_place'] else 'STOPPED_OR_FAILED_ROUTE_NOT_PASS'
    if optimize:
        row['status']='PASS_HOLD_OPTIMIZE_TOOL_NOT_STA' if process.returncode==0 and 'CLOSURE_MATCHED_ROUTE_FLOW_COMPLETE' in log and route_adf.exists() and not re.search(r'(?m)^E:',log) and not row['unexpected_synthesis_or_place'] and imp.states(se.PROJECT).get('Route Optimize')=='OK' else 'STOPPED_OR_FAILED_HOLD_OPTIMIZE'
    row['artifacts']=[{'path':str(p),'sha256':c.sha(p),'bytes':p.stat().st_size} for p in [log_path,route_log,route_adf] if p.exists()]
    for path,digest in protected.items():
        if c.sha(path)!=digest:raise RuntimeError('protected input changed during Route')
    persist();c.verify();print(row['status'],row['seconds'],row['final_unrouted_overused'],flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('stage',choices=['route','route_optimize'],nargs='?',default='route')
    main(parser.parse_args().stage)
