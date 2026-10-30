"""Test the documented post-synthesis SCF entry on an unchanged placed DB."""
from pathlib import Path
import argparse
import re
import run as c
import implementation as imp
import timing

FOLDER=imp.OUT/'constrained'
PROJECT=FOLDER/'capacity_soc.pds'


def main():
    imp.no_other_heavy()
    if (FOLDER/'scf_entry.json').exists():
        raise RuntimeError('single SCF entry test only')
    protected=c.read(c.EVIDENCE/'CONSTRAINT_PERSIST.json')['protected_unchanged']
    placed=FOLDER/('prj_tasks/pnr_1/place_route/'+c.TOP+'_plc.adf')
    before=c.sha(placed)
    script=FOLDER/'scf_entry.tcl'
    scf=FOLDER/'constraints/closure.scf'
    sources=[c.REPO/'experiments/vision_closure'/name for name in ['cdc_boundaries.fdc','irq_boundary.fdc']]
    scf.write_text('\n'.join(p.read_text() for p in sources))
    script.write_text('open_project {'+PROJECT.as_posix()+'}\n'+
        'add_constraint {'+scf.as_posix()+'}\nsave_project\n'+
        'open_design -action place\n'+
        'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\n'+
        'puts "CLOSURE_SCF_REOPEN_REPORT_COMPLETE_NO_SOURCE"\nexit\n')
    step=c.step(FOLDER,'scf_entry',[c.PDS,'-file',script],300)
    log=(FOLDER/'scf_entry.log').read_text(errors='replace')
    errors=[line for line in log.splitlines() if line.startswith(('E:','C:')) and 'STA-3009: The clock clk_25M is not connected' not in line]
    for path,digest in protected.items():
        if c.sha(path)!=digest:
            raise RuntimeError('protected original changed')
    if c.sha(placed)!=before:
        raise RuntimeError('SCF timing read modified Place DB')
    row={'status':'FAIL_SCF_ENTRY' if errors or step['exit_code'] else 'REPORT_GENERATED_NOT_YET_AUDITED',
        'step':step,'project':str(PROJECT),'scf':str(scf),'scf_sha256':c.sha(scf),
        'source_sha256':{str(p):c.sha(p) for p in sources},'errors':errors,
        'placed_adf_sha256_unchanged':before,'no_synthesis_place_route_executed':not bool(re.search(r'Executing\s*:\s*(compile|synthesize|place|route)\s',log))}
    c.write(c.EVIDENCE/'SCF_ENTRY.json',row)
    if not errors and step['exit_code']==0:
        timing.extract(FOLDER,'place',c.EVIDENCE/'TIMING_PLACE_SCF.json')
    print(row['status'],errors,flush=True)
    c.verify()


def mapped(force=False):
    imp.gate()
    imp.no_other_heavy()
    record=c.read(imp.OUT/'RESULT.json')
    if record['status']!='PASS_PLACE' or (FOLDER/('map_scf_force.json' if force else 'map_scf.json')).exists():
        raise RuntimeError('one constraint-only Device Map of the qualified netlist')
    if force and not any('already been run' in s for s in c.read(c.EVIDENCE/'SCF_MAP.json')['errors']):
        raise RuntimeError('force only recovers the evidenced task-state preflight rejection')
    scf=FOLDER/'constraints/closure.scf'
    before={str(p):c.sha(p) for p in [imp.PROJECT,Path(record['adf']['path']),
        imp.OUT/('prj_tasks/pnr_1/place_route/'+c.TOP+'_plc.adf')]}
    name='map_scf_force' if force else 'map_scf'
    script=FOLDER/(name+'.tcl')
    script.write_text('open_project {'+PROJECT.as_posix()+'}\nset_option max_threads 16\n'+
        'add_constraint {'+scf.as_posix()+'}\n'+
        'set_option -options {input_db_file {'+Path(record['adf']['path']).as_posix()+'} override_pcf true} [get_actions dev_map -of_objects [get_tasks pnr_1]]\n'+
        ('dev_map -force_to_run -input_db_file {'+Path(record['adf']['path']).as_posix()+'}\nsave_project\nexit\n' if force else
         'launch_tasks [get_tasks pnr_1] -to_action dev_map\n'+
         'set code [catch {wait_on_tasks [get_tasks pnr_1] -to_action dev_map -timeout 5} message]\n'+
         'puts "CLOSURE_SCF_MAP_WAIT code=$code message=$message"\ncatch {stop_flow -all}\nsave_project\nif {$code} {exit 2}\nexit\n'))
    result=c.step(FOLDER,name,[c.PDS,'-file',script],360)
    log=(FOLDER/(name+'.log')).read_text(errors='replace')
    errors=[s for s in log.splitlines() if s.startswith('E:')]
    for path,digest in before.items():
        if c.sha(path)!=digest:raise RuntimeError('protected input changed')
    artifact=FOLDER/('prj_tasks/pnr_1/device_map/'+c.TOP+'_map.adf')
    row={'status':'MAP_COMPLETE_PENDING_CONSTRAINT_AUDIT' if result['exit_code']==0 and not errors else 'FAIL_MAP_SCF',
        'step':result,'errors':errors,'scf_sha256':c.sha(scf),'protected_unchanged':before,
        'unexpected_compile_synthesis':bool(re.search(r'Executing\s*:\s*(compile|synthesize)\s',log)),
        'map_adf':{'path':str(artifact),'sha256':c.sha(artifact) if artifact.exists() else None},
        'manual_basis':'UG990102 ADS Synthesis p9/p12: SCF applies at dev_map, not an already-loaded Place workspace',
        'old_place_compatible':'NOT_YET_PROVEN_NO_ROUTE_STARTED'}
    c.write(c.EVIDENCE/('SCF_MAP_FORCE.json' if force else 'SCF_MAP.json'),row)
    c.verify()
    print(row['status'],errors,flush=True)


def exact_map(alias=False):
    imp.gate();imp.no_other_heavy()
    source=c.read(c.EVIDENCE/'SCF_SYNTH_ENDPOINTS.json')
    scf=Path(source['scf'])
    name='map_exact_alias' if alias else 'map_exact'
    if c.sha(scf)!=source['scf_sha256'] or (FOLDER/(name+'.json')).exists():
        raise RuntimeError('single exact endpoint mapping gate')
    original_scf=scf
    if alias:
        failure=c.read(c.EVIDENCE/'SCF_EXACT_MAP.json')
        if failure['status']!='FAIL_EXACT_MAP' or len(failure['errors'])!=4 or not all(re.search(r'line number: 9[67]\)',s) for s in failure['errors']):
            raise RuntimeError('alias recovery requires only the two evidenced IRQ writer aliases')
        scf=scf.with_name('closure_synth_alias.scf')
        text=original_scf.read_text()
        for signal in ['irq_source','irq_meta']:
            old='g_npu.u_npu_endpoint/irq_boundary/'+signal+'_vname'
            if text.count(old)!=2:raise RuntimeError('unexpected IRQ alias count')
            text=text.replace(old,old[:-6])
        scf.write_text(text)
    record=c.read(imp.OUT/'RESULT.json')
    before={str(p):c.sha(p) for p in [imp.PROJECT,Path(record['adf']['path']),
        imp.OUT/('prj_tasks/pnr_1/place_route/'+c.TOP+'_plc.adf')]}
    script=FOLDER/(name+'.tcl')
    script.write_text('open_project {'+PROJECT.as_posix()+'}\nset_option max_threads 16\n'+
        'remove_constraint {'+(original_scf.as_posix() if alias else (FOLDER/'constraints/closure.scf').as_posix())+'}\n'+
        'add_constraint {'+scf.as_posix()+'}\n'+
        'dev_map -force_to_run -input_db_file {'+Path(record['adf']['path']).as_posix()+'}\nsave_project\nexit\n')
    result=c.step(FOLDER,name,[c.PDS,'-file',script],360)
    log=(FOLDER/(name+'.log')).read_text(errors='replace')
    errors=[s for s in log.splitlines() if s.startswith('E:')]
    for path,digest in before.items():
        if c.sha(path)!=digest:raise RuntimeError('protected input changed')
    artifact=FOLDER/('prj_tasks/pnr_1/device_map/'+c.TOP+'_map.adf')
    row={'status':'MAP_COMPLETE_PENDING_CONSTRAINT_AUDIT' if result['exit_code']==0 and not errors else 'FAIL_EXACT_MAP',
        'step':result,'errors':errors,'scf_sha256':c.sha(scf),'protected_unchanged':before,
        'unexpected_compile_synthesis':bool(re.search(r'Executing\s*:\s*(compile|synthesize)\s',log)),
        'map_adf':{'path':str(artifact),'sha256':c.sha(artifact) if artifact.exists() else None},
        'old_place_compatible':'NOT_YET_PROVEN_NO_ROUTE_STARTED'}
    c.write(c.EVIDENCE/('SCF_EXACT_ALIAS_MAP.json' if alias else 'SCF_EXACT_MAP.json'),row);c.verify()
    print(row['status'],errors,flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('stage',choices=['workspace','map','map-force','exact-map','exact-alias'],default='workspace',nargs='?')
    a=p.parse_args()
    if a.stage=='workspace':main()
    elif a.stage in ['exact-map','exact-alias']:exact_map(a.stage=='exact-alias')
    else:mapped(a.stage=='map-force')
