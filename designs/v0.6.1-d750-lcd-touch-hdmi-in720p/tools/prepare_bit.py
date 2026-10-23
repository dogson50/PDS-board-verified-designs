"""Prepare SRAM bit generation only after functional/identity/all-corner gates."""
from pathlib import Path
import hashlib,json,sys
from check_timing import check
from physical_gate import verify_physical
R=Path(__file__).resolve().parents[1];route=R/'evidence'/sys.argv[1]
assert route.is_dir() and route.name.startswith('pds_route_')
process=json.loads((route/'PROCESS.json').read_text(encoding='utf-8-sig'))
assert process['exit_code']==0 and process['stage']=='route' and process['lease_released']
assert 'D750_LCD_ROUTED_REPORTS_DONE' in (route/'stdout.log').read_text()
for manifest in ('RTL_INPUTS_SHA256.json','COMPLETE_INPUTS_SHA256.json','PHYSICAL_EXTRA_INPUTS_SHA256.json'):
    for name,h in json.loads((R/'evidence'/manifest).read_text()).items():
        assert hashlib.sha256((R/name).read_bytes()).hexdigest()==h,('input drift',name)
assert json.loads((R/'evidence/directed_r1/RESULT.json').read_text())['status']=='PASS'
assert json.loads((R/'evidence/host_verify_r1/RESULT.json').read_text())['status']=='PASS'
smoke=json.loads((R/'evidence/freertos_smoke_r2/RESULT.json').read_text());assert smoke['status']=='PASS'
result=check((route/'stdout.log').stat().st_ctime)
(route/'TIMING_CHECK.json').write_text(json.dumps(result,indent=2))
assert result['passed'],'All 12 fresh timing summaries must pass before bit generation'
physical=verify_physical(route)
tcl=f'''open_project {{{(R/'project/D750_LCD_TOUCH.pds').as_posix()}}}
set_option max_threads 8
gen_bit_stream -force_to_run -input_db_file {{{(R/'project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf').as_posix()}}}
save_project
puts D750_LCD_BIT_DONE
exit
'''
(R/'project/generate_bit.tcl').write_text(tcl)
(R/'evidence/BIT_GATE.json').write_text(json.dumps(dict(status='PASS',route_evidence=route.relative_to(R).as_posix(),
    timing_check_sha256=hashlib.sha256((route/'TIMING_CHECK.json').read_bytes()).hexdigest(),
    routed_database='project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf',
    routed_database_sha256=hashlib.sha256((R/'project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf').read_bytes()).hexdigest(),
    generated_flow_sha256=hashlib.sha256((R/'project/generate_bit.tcl').read_bytes()).hexdigest(),physical_constraints=physical,directed_pass=True,host_ui_pass=True,freertos_smoke_pass=True),indent=2))
print('All functional/identity/12 timing gates passed. Bit generation prepared.')
