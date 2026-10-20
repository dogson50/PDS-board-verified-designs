open_project {A:/PDS-D750-lab-20261020/real175-seed2-decon0-route-h20-10/D750.pds}
set_option max_threads 16
route_optimize -force_to_run -input_db_file {A:/PDS-D750-lab-20261020/real175-seed2-decon0-route-h20-10/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_route.adf} -fix_hold_violation_in_route TRUE -fix_hold_violation_threshold_for_clock_path_cross_srb 20 -fix_hold_violation_threshold_for_clk_tree 10
report_timing -force_to_run -max_path 100 -nworst 1 -report_max_skew -report_exception TRUE
save_project
exit
