open_project {D:/PDS_builds/V061_20261028/I10C_SOC_SELECTED_R12/D750_LCD_TOUCH.pds}
set_option max_threads 16
set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal optimize_routing_recovery true} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 100 fix_hold_violation_threshold_for_clk_tree 50} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
puts D750_PHYSICAL_NORMAL16_CONFIGURED
save_project
foreach action {dev_map place route route_optimize report_timing} {
    if {$action eq "report_timing"} {
        set_option -options {max_path 1000 nworst 1 report_max_skew true report_exception true} [get_actions report_timing -of_objects [get_tasks pnr_1]]
    }
    puts "D750_LCD_${action}_START [clock format [clock seconds] -format {%Y-%m-%dT%H:%M:%S%z}]"
    launch_tasks [get_tasks pnr_1] -to_action $action
    wait_on_tasks [get_tasks pnr_1] -to_action $action
    puts "D750_LCD_${action}_DONE [clock format [clock seconds] -format {%Y-%m-%dT%H:%M:%S%z}]"
    save_project
}
puts D750_LCD_ROUTED_REPORTS_DONE
save_project
exit
