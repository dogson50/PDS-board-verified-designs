"""Create the candidate-only PDS implementation script from the frozen synthesis script."""
import argparse
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("candidate", type=Path, help="candidate directory containing impl.tcl")
parser.add_argument("--output", type=Path, help="output P&R Tcl path; defaults to candidate/pnr_candidate.tcl")
args = parser.parse_args()
candidate = args.candidate.resolve()
output = (args.output or (candidate / "pnr_candidate.tcl")).resolve()
source = candidate / "impl.tcl"
text = source.read_text(encoding="utf-8")
marker = "wait_on_tasks [get_tasks {syn_1}] -to_action synthesize"
head = text[:text.index(marker) + len(marker)]
tail = f'''
set_option {{max_threads}} {{16}}
set_option -options {{override_pcf TRUE}} [get_actions dev_map -of_objects [get_tasks pnr_1]]
set_option -options {{input_db_file {candidate.as_posix()}/prj_tasks/syn_1/synthesize/d750_b044_lcd_touch_integration_syn.adf override_pcf true}} [get_actions dev_map -of_objects [get_tasks pnr_1]]
set_option -options {{ input_db_file {{{candidate.as_posix()}/prj_tasks/syn_1/synthesize/d750_b044_lcd_touch_integration_syn.adf}}}} [get_actions dev_map -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks {{pnr_1}}] -to_action dev_map
wait_on_tasks [get_tasks {{pnr_1}}] -to_action dev_map
set_option {{max_threads}} {{16}}
set_option -options {{strategy 0}} [get_tasks pnr_1]
set_option -options {{gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false}} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {{mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable}} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {{route_mode normal optimize_routing_recovery true}} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {{fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 100 fix_hold_violation_threshold_for_clk_tree 50}} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
set_option -options {{ gplace_seed {{5}}}} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {{ refineplacement_iteration {{50}} dispose_dram_prior {{Disable}} dispose_carrychain_prior {{Disable}} optimize_dp_recovery {{true}} optimize_rp_recovery {{true}} planning_before_place {{Enable}}}} [get_actions place -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks {{pnr_1}}] -to_action place
wait_on_tasks [get_tasks {{pnr_1}}] -to_action place
launch_tasks [get_tasks {{pnr_1}}] -to_action route
wait_on_tasks [get_tasks {{pnr_1}}] -to_action route
set_option -options {{ fix_hold_violation_threshold_for_clock_path_cross_srb {{100}} fix_hold_violation_threshold_for_clk_tree {{50}}}} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks {{pnr_1}}] -to_action route_optimize
wait_on_tasks [get_tasks {{pnr_1}}] -to_action route_optimize
set_option -options {{max_path 1000 nworst 1 report_max_skew true report_exception true}} [get_actions report_timing -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks {{pnr_1}}] -to_action report_timing
wait_on_tasks [get_tasks {{pnr_1}}] -to_action report_timing
set_option -options {{input_db_file {candidate.as_posix()}/prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_pnr.adf func_sim_only true sdf_annotate false}} [get_actions gen_netlist -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks {{pnr_1}}] -to_action gen_netlist
wait_on_tasks [get_tasks {{pnr_1}}] -to_action gen_netlist
set_option -options {{input_db_file {candidate.as_posix()}/prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_pnr.adf}} [get_actions gen_bit_stream -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks {{pnr_1}}] -to_action gen_bit_stream
wait_on_tasks [get_tasks {{pnr_1}}] -to_action gen_bit_stream
save_project
exit
'''
output.write_text(head + tail, encoding="utf-8")
print(output)
