"""Same route, different extra hold-fix targets; actual timing requirements stay fixed."""
from pathlib import Path
import hashlib,json,sys,zipfile
R=Path(__file__).resolve().parents[1];P=R/'project';old=R/'evidence'/sys.argv[1]
cross,tree=map(int,sys.argv[2:4]);assert 0<tree<=cross<=100
process=json.loads((old/'PROCESS.json').read_text(encoding='utf-8-sig'))
assert process['exit_code']==0 and process['lease_released']
archive=old/'physical_checkpoint.zip';assert not archive.exists()
files=[P/'D750_LCD_TOUCH.pds']+[f for f in (P/'prj_tasks/pnr_1').rglob('*') if f.is_file() and f.suffix in ('.adf','.db','.prt','.log','.plr','.ror','.rur','.cgs','.ptemp')]
with zipfile.ZipFile(archive,'x',zipfile.ZIP_DEFLATED,compresslevel=3) as z:
    for f in files:z.write(f,f.relative_to(P).as_posix())
route=old/'frozen_input_route.adf';assert not route.exists();route.write_bytes((P/'prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_route.adf').read_bytes())
(old/'CHECKPOINT_FILES_SHA256.json').write_text(json.dumps({f.relative_to(P).as_posix():hashlib.sha256(f.read_bytes()).hexdigest() for f in files},indent=2))
(old/'DECISION.json').write_text(json.dumps(dict(status='REJECT_DDR_SETUP',seed=3,archive_sha256=hashlib.sha256(archive.read_bytes()).hexdigest(),
    reason='CPU setup +0.164ns; one DDR PHY setup -0.006ns after 100/50ps extra hold repair. Retain placement/preroute; evaluate 50/25ps extra targets with hold repair enabled.'),indent=2))
with zipfile.ZipFile(R/'evidence/pds_route_20261019_183452/physical_checkpoint.zip') as z:(P/'D750_LCD_TOUCH.pds').write_bytes(z.read('D750_LCD_TOUCH.pds'))
flow=P/f'hold_seed3_{cross}_{tree}.tcl';assert not flow.exists()
flow.write_text(f'''open_project {{{(P/'D750_LCD_TOUCH.pds').as_posix()}}}
set_option max_threads 8
set_option -options {{gplace_seed 3}} [get_actions pnr -of_objects [get_tasks pnr_1]]
route_optimize -force_to_run -input_db_file {{{route.as_posix()}}} -fix_hold_violation_in_route TRUE -fix_hold_violation_threshold_for_clock_path_cross_srb {cross} -fix_hold_violation_threshold_for_clk_tree {tree}
save_project
set_option -options {{max_path 1000 nworst 1 report_max_skew true report_exception true}} [get_actions report_timing -of_objects [get_tasks pnr_1]]
report_timing -force_to_run -input_db_file {{{(P/'prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf').as_posix()}}}
save_project
puts D750_LCD_ROUTED_REPORTS_DONE
exit
''')
(R/'evidence'/f'HOLD_SEED3_{cross}_{tree}_PLAN.json').write_text(json.dumps(dict(seed=3,extra_hold_targets_ps=[cross,tree],
    hold_fix_enabled=True,input_route=str(route),input_route_sha256=hashlib.sha256(route.read_bytes()).hexdigest(),
    flow_sha256=hashlib.sha256(flow.read_bytes()).hexdigest(),clocks_timing_requirements_rtl_unchanged=True),indent=2))
print('Frozen seed3 pre-hold route; prepared extra hold targets',cross,tree)
