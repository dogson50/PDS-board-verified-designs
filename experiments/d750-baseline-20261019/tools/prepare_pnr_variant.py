"""Reuse a completed, audited mapping for placement-only experiments.

No copied placement/route/timing outputs: each variant must generate its own.
The base project's relocated RTL remains an input, never an output destination.
"""
from pathlib import Path
import argparse, hashlib, json, shutil

def sha(path):return hashlib.sha256(path.read_bytes()).hexdigest()

def prepare(base, dst, seed, decongestion, lut6d=False, refine=50):
    base=base.resolve();dst=dst.resolve()
    assert (base/'INPUTS.json').is_file()
    mapped=base/'prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test_map.adf'
    assert mapped.is_file()
    dst.mkdir(parents=True,exist_ok=False)
    shutil.copy2(base/'D750.pds',dst/'D750.pds')
    shutil.copytree(base/'prj_tasks/syn_1',dst/'prj_tasks/syn_1')
    shutil.copytree(base/'prj_tasks/pnr_1/device_map',dst/'prj_tasks/pnr_1/device_map')
    design='colorbar2hdmi_ddr_test'
    place_dir=(dst/'prj_tasks/pnr_1/place_route').as_posix()
    script=f'''open_project {{{dst.as_posix()}/D750.pds}}
set_option max_threads 16
set_option -options {{gplace_seed {seed} gplace_times 1 saved_outcome 1 parallel 1}} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {{mode normal plc_decongestion {decongestion} refineplacement_iteration {refine} dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable{' logic_optimize_lut6d TRUE' if lut6d else ''}}} [get_actions place -of_objects [get_tasks pnr_1]]
place -force_to_run -input_db_file {{{dst.as_posix()}/prj_tasks/pnr_1/device_map/{design}_map.adf}} -gplace_seed {seed} -plc_decongestion {decongestion}
route -force_to_run -input_db_file {{{place_dir}/{design}_plc.adf}}
route_optimize -force_to_run -input_db_file {{{place_dir}/{design}_route.adf}} -fix_hold_violation_in_route TRUE -fix_hold_violation_threshold_for_clock_path_cross_srb 100 -fix_hold_violation_threshold_for_clk_tree 50
report_timing -force_to_run -max_path 100 -nworst 1 -report_max_skew -report_exception TRUE
save_project
exit
'''
    (dst/'variant.tcl').write_text(script,encoding='utf-8')
    result=dict(base=str(base),seed=seed,plc_decongestion=decongestion,refineplacement_iteration=refine,threads=16,logic_optimize_lut6d=lut6d,
                mapped_input_sha256=sha(mapped),base_manifest_sha256=sha(base/'INPUTS.json'),
                project_before_run_sha256=sha(dst/'D750.pds'),tcl_sha256=sha(dst/'variant.tcl'),
                scope='same synthesis and device mapping; independent placement, route and timing',
                working_directory=str(dst),invocation='run_pds.py variant.tcl (PDS cwd must be the candidate directory)')
    base_result=base/'RESULT.json'
    if base_result.is_file():
        clock=json.loads(base_result.read_text()).get('performance',{}).get('soc_clk_170',{})
        if 'requested_mhz' in clock:result['actual_requested_mhz']=clock['requested_mhz']
    (dst/'INPUTS.json').write_text(json.dumps(result,indent=2))
    print(json.dumps(result,indent=2))

if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('--base',type=Path,required=True)
    ap.add_argument('--output',type=Path,required=True)
    ap.add_argument('--seed',type=int,required=True)
    ap.add_argument('--decongestion',type=int,default=1)
    ap.add_argument('--lut6d',action='store_true')
    ap.add_argument('--refine',type=int,default=50)
    a=ap.parse_args();prepare(a.base,a.output,a.seed,a.decongestion,a.lut6d,a.refine)
