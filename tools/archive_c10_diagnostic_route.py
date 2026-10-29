"""Archive the single stopped Route without changing any physical database."""
import json
import re
import shutil

from run_c10_diagnostic_route import OUT, SOURCE, EVIDENCE, EXPECTED, verify
from run_c10_boot_placement import REPO, sha, write

verify()
record=json.loads((OUT/'RESULT.json').read_text())
if record['status']!='STOPPED_DIAGNOSTIC_NOT_FINAL_ROUTE_FAIL':
    raise RuntimeError('unexpected Route state; inspect before archiving')
log=OUT/'prj_tasks/pnr_1/place_route/run_route.log'
text=log.read_text(errors='replace')
iterations=[{'iteration':int(a),'iteration_route_seconds':float(b),'unrouted':int(c),'overused':int(d)}
            for a,b,c,d in re.findall(r'Unrouted general nets at iteration (\d+) \(MT total route time: ([\d.]+) sec\): (\d+)\(overused: (\d+)\)',text)]
if not iterations:
    raise RuntimeError('missing real Router progress')
record['router_iterations']=iterations
record['final_observed']=iterations[-1]
record['total_route_nets']=int(re.search(r'Total route nets size: (\d+)',text).group(1))
record['clock_route']='PASS_ZERO_UNROUTED_CLOCK_NETS_NOT_FULL_ROUTE_PASS'
record['pre_route_timing_raw']={'wns':-963,'tns':-5589,'whs':-1797,'ths':-2227397,
    'scope':'INTERMEDIATE_ROUTER_ESTIMATE_TOOL_RAW_UNITS_NOT_FINAL_MULTICORNER_STA'}
record['control_qualification']={
    'wait_timeout_returns_tcl_zero':True,'native_stop_flow_returned':1,
    'stop_method':'After snapshot, CTRL_C only to verified isolated worker console; no force kill or process-tree termination.',
    'worker_exit_code':-1073741510,'pds_followup':'Flow-0189 is caused by deliberate console interruption; not a natural router failure.',
    'actual_script_sha256':sha(OUT/'route.tcl'),
    'interrupt_audit_sha256':sha(OUT/'CONSOLE_INTERRUPT.json')}
record['route_sta_bitstream_board']={'route':'STOPPED_NOT_PASS_NOT_NATURAL_FAIL','sta':'PENDING','bitstream':'PENDING','board':'PENDING'}
record['individual_blocked_net_names']='NOT_EXPORTED_BY_THIS_INTERRUPTED_RUN; do not infer exact blocked nets from module occupancy or pre-route windows.'
record['physical_evidence']={'pre_route_cgs_sha256':sha(OUT/'prj_tasks/pnr_1/place_route/pre_route.cgs'),
                           'protected_placed_adf_sha256':EXPECTED['prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_plc.adf']}
write(OUT/'RESULT.json',record)
write(EVIDENCE/'RESULT.json',record)
for source,name in [(log,'run_route.log'),(OUT/'prj_tasks/pnr_1/place_route/pre_route.cgs','pre_route.cgs'),
                    (OUT/'CONSOLE_INTERRUPT.json','CONSOLE_INTERRUPT.json'),(OUT/'route.tcl','actual_route.tcl')]:
    shutil.copy2(source,EVIDENCE/name)
print(json.dumps({'status':record['status'],'seconds':record['elapsed_seconds'],'final':record['final_observed']}))
