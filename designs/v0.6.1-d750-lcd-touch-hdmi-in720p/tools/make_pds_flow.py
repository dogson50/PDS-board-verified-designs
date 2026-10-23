"""Generate a local PDS project with D750 clocks and physical strategy."""
from pathlib import Path
import hashlib,json,re
root=Path(__file__).resolve().parents[1];p=root/'project'
release=root.parent/'d750_upstream/designs/v0.4.0-d750-d715-cpu170'
sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
from verify_parent import verify
verify()
reference=(release/'evidence/reports/full_rebuild_NOT_RUN.tcl').read_text()
sources=[]
for name,flags in re.findall(r'^add_design "([^"]+)"([^\n]*)',reference,re.M):
    path=p/'snapshot'/name.split('/snapshot/',1)[1]
    assert path.exists(),path
    sources.append((path,flags.strip()))
for name in ('soc_irq_controller.v','soc_touch_irq.v','soc_machine_timer.v'):
    sources.append((p/'snapshot/source/soc'/name,'-library work'))
constraints=[p/'main170.fdc',p/'D635_GSHARE_DECONGESTION.fdc',p/'lcd_touch_pins.fdc']
pins={}
for f in constraints:
    for port,pin in re.findall(r'define_attribute\s+\{p:([^}]+)\}\s+\{PAP_IO_LOC\}\s+\{([^}]+)\}',f.read_text()):
        assert pin not in pins or pins[pin]==port,(pin,port,pins.get(pin))
        pins[pin]=port
# The initial application is part of this candidate's identity.
blob=(root/'software/freertos_demo/build/freertos_demo.bin').read_bytes();blob+=bytes(-len(blob)%4)
boot=p/'snapshot/source/soc/boot_image.memh'
boot.write_text('@00000800\n'+'\n'.join(f'{int.from_bytes(blob[i:i+4],"little"):08x}' for i in range(0,len(blob),4))+'\n')
headers=[p/'snapshot/source'/x for x in ('cpu/core','ethernet','soc')]
tcl=[f'create_project {{{(p/"D750_LCD_TOUCH.pds").as_posix()}}} -project_type rtl -force -syn_tool ads -in_process',
     'set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676',
     'set_option max_threads 8']
for path,flags in sources:tcl.append(f'add_design {{{path.as_posix()}}} {flags}')
for path in constraints:tcl.append(f'add_constraint {{{path.as_posix()}}}')
incs=' '.join('{'+x.as_posix()+'}' for x in headers)
tcl += [f'set_option -options {{top_module colorbar2hdmi_ddr_test include_path {{{incs}}} verilog_standard SystemVerilog loop_limit 8192}} [get_filesets design_1]',
'''launch_tasks [get_tasks syn_1] -to_action compile
wait_on_tasks [get_tasks syn_1] -to_action compile
set_option -options {top_module colorbar2hdmi_ddr_test top_library work} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 1000 nworst 1 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize
puts D750_LCD_SYNTH_DONE
save_project
if {![info exists ::env(XINGSHU_PDS_STAGE)] || $::env(XINGSHU_PDS_STAGE) eq "synth"} {exit}
set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal optimize_routing_recovery true} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 100 fix_hold_violation_threshold_for_clk_tree 50} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
foreach action {dev_map place route route_optimize report_timing} {
    if {$action eq "report_timing"} {
        set_option -options {max_path 1000 nworst 1 report_max_skew true report_exception true} [get_actions report_timing -of_objects [get_tasks pnr_1]]
    }
    launch_tasks [get_tasks pnr_1] -to_action $action
    wait_on_tasks [get_tasks pnr_1] -to_action $action
    puts "D750_LCD_${action}_DONE"
    save_project
}
puts D750_LCD_ROUTED_REPORTS_DONE
save_project
exit
''']
(p/'run_integration.tcl').write_text('\n'.join(tcl))
route=tcl[-1][tcl[-1].index('set_option -options {strategy 0}'):]
(p/'resume_route.tcl').write_text(f'open_project {{{(p/"D750_LCD_TOUCH.pds").as_posix()}}}\nset_option max_threads 8\n'+route)
allfiles={x for x,_ in sources}|set(constraints)|{boot,p/'run_integration.tcl',p/'resume_route.tcl'}
for directory in (p/'snapshot/source',p/'snapshot/ipcore'):
    allfiles|={f for f in directory.rglob('*') if f.is_file() and f.suffix.lower() in ('.v','.sv','.vh','.idf','.mem','.hex','.mif','.memh')}
(root/'evidence/RTL_INPUTS_SHA256.json').write_text(json.dumps({f.relative_to(root).as_posix():sha(f) for f in sorted(allfiles)},indent=2))
(root/'evidence/PDS_PROFILE.json').write_text(json.dumps(dict(sources=len(sources),device='PG2L200H-6-FBB676',
    max_threads=8,seed=5,mode='normal',fanout_guide=64,hold_targets_ps=[100,50],
    cpu_nominal_hz=170000000,pin_assignments=len(pins),timing_exceptions_added=False,
    boot_firmware_sha256=sha(root/'software/freertos_demo/build/freertos_demo.bin')),indent=2))
print(f'PDS inputs frozen: {len(sources)} sources, {len(pins)} unique pins, 8 threads, normal/seed5, hold100/50')
