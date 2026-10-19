"""Retain completed physical evidence before a serial same-netlist seed trial."""
from pathlib import Path
import hashlib,json,re,sys,zipfile
R=Path(__file__).resolve().parents[1];P=R/'project';old=R/'evidence'/sys.argv[1];seed=int(sys.argv[2])
assert 0<seed<100 and json.loads((old/'PROCESS.json').read_text(encoding='utf-8-sig'))['lease_released']
archive=old/'physical_checkpoint.zip';assert not archive.exists()
files=[P/'D750_LCD_TOUCH.pds',P/'run_integration.tcl',P/'resume_route.tcl']
for d in ('prj_tasks/syn_1/synthesize','prj_tasks/pnr_1'):
    files += [f for f in (P/d).rglob('*') if f.is_file() and (f.suffix in ('.adf','.db','.prt','.log','.plr','.ror','.rur','.cgs','.ptemp') or f.name.endswith('.options'))]
with zipfile.ZipFile(archive,'x',zipfile.ZIP_DEFLATED,compresslevel=3) as z:
    for f in files:z.write(f,f.relative_to(P).as_posix())
(old/'CHECKPOINT_FILES_SHA256.json').write_text(json.dumps({f.relative_to(P).as_posix():hashlib.sha256(f.read_bytes()).hexdigest() for f in files},indent=2))
previous_flow=json.loads((old/'PROCESS.json').read_text(encoding='utf-8-sig')).get('flow','')
previous_seed=re.search(r'(?:route_seed|hold_seed)(\d+)',previous_flow)
(old/'DECISION.json').write_text(json.dumps(dict(status='REJECT_TIMING',seed=int(previous_seed.group(1)) if previous_seed else 5,
    archive_sha256=hashlib.sha256(archive.read_bytes()).hexdigest(),reason='Slow setup negative; no bit generated/programmed',
    next_trial_seed=seed,rtl_constraints_clock_unchanged=True),indent=2))
text=(P/'resume_route.tcl').read_text();text=text.replace('gplace_seed 5','gplace_seed '+str(seed))
# Device map is unchanged; seed change invalidates placement and its successors.
text=text.replace('foreach action {dev_map place route route_optimize report_timing}', 'foreach action {place route route_optimize report_timing}')
needle='    launch_tasks [get_tasks pnr_1] -to_action $action\n    wait_on_tasks [get_tasks pnr_1] -to_action $action'
body='''    array set dbnames {place map route plc route_optimize route report_timing pnr}
    if {$action eq "place"} {
        set input_db [file join [pwd] prj_tasks pnr_1 device_map colorbar2hdmi_ddr_test_map.adf]
        place -force_to_run -input_db_file $input_db -gplace_seed SEED_VALUE
    } else {
        set input_db [file join [pwd] prj_tasks pnr_1 place_route colorbar2hdmi_ddr_test_$dbnames($action).adf]
        $action -force_to_run -input_db_file $input_db
    }'''.replace('SEED_VALUE',str(seed))
assert needle in text
text=text.replace(needle,body)
target=P/f'route_seed{seed}.tcl';assert not target.exists();target.write_text(text)
(R/'evidence'/f'SEED{seed}_PLAN.json').write_text(json.dumps(dict(seed=seed,flow=target.relative_to(R).as_posix(),
    flow_sha256=hashlib.sha256(target.read_bytes()).hexdigest(),prior_evidence=old.relative_to(R).as_posix(),
    max_threads=8,rtl_constraints_clock_unchanged=True,physical_only=True),indent=2))
# PDS direct input_db_file actions disable earlier stages in the saved project.
# Restore the archived full-flow project shell (same mapped input identities),
# rather than editing undocumented XML flags or resynthesizing the SoC.
base=R/'evidence/pds_route_20261019_183452/physical_checkpoint.zip'
with zipfile.ZipFile(base) as z:(P/'D750_LCD_TOUCH.pds').write_bytes(z.read('D750_LCD_TOUCH.pds'))
print('Retained',archive.stat().st_size,'bytes; prepared same-netlist seed',seed)
