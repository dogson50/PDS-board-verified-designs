open_project {A:/PDS-D750-CPU-work/experiments/d750-baseline-20261019/evidence/pnr_sweep/fanout160-seed9-default/D750.pds}
set_option max_threads 16
set_option -options {gplace_seed 9 gplace_times 1 saved_outcome 1 parallel 1} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {plc_decongestion 1} [get_actions place -of_objects [get_tasks pnr_1]]
place -force_to_run -input_db_file {A:/PDS-D750-CPU-work/experiments/d750-baseline-20261019/evidence/pnr_sweep/fanout160-seed9-default/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test_map.adf} -gplace_seed 9 -plc_decongestion 1
route -force_to_run -input_db_file {A:/PDS-D750-CPU-work/experiments/d750-baseline-20261019/evidence/pnr_sweep/fanout160-seed9-default/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_plc.adf}
route_optimize -force_to_run -input_db_file {A:/PDS-D750-CPU-work/experiments/d750-baseline-20261019/evidence/pnr_sweep/fanout160-seed9-default/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_route.adf} -fix_hold_violation_in_route TRUE -fix_hold_violation_threshold_for_clock_path_cross_srb 100 -fix_hold_violation_threshold_for_clk_tree 50
report_timing -force_to_run -max_path 100 -nworst 1 -report_max_skew -report_exception TRUE
save_project
exit
