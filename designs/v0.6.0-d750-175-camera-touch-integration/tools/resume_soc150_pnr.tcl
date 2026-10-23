# Resume only the frozen SoC150 project after successful synthesis.
if {![info exists ::env(D750_SOC_CANDIDATE)]} {
    error "Set D750_SOC_CANDIDATE to the frozen candidate directory"
}
set candidate [file normalize $::env(D750_SOC_CANDIDATE)]
set project [file join $candidate SOC150_NPU1.pds]
if {![file exists $project] || ![file exists [file join $candidate INPUT_MANIFEST.json]]} {
    error "Frozen project or input manifest missing"
}
open_project $project
set_option max_threads 16
set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal optimize_routing_recovery true} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 100 fix_hold_violation_threshold_for_clk_tree 50} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
set actions {dev_map place route route_optimize report_timing}
if {[info exists ::env(D750_SOC_AFTER_CDC_MAP)] && $::env(D750_SOC_AFTER_CDC_MAP) eq "1"} {
    if {![file exists [file join $candidate CDC_MAP_APPLIED.txt]]} {
        error "Refusing to skip map: CDC_MAP_APPLIED marker missing"
    }
    set actions {place route route_optimize report_timing}
}
foreach action $actions {
    if {$action eq "report_timing"} {
        set_option -options {max_path 1000 nworst 1 report_max_skew true report_exception true} [get_actions report_timing -of_objects [get_tasks pnr_1]]
    }
    launch_tasks [get_tasks pnr_1] -to_action $action
    wait_on_tasks [get_tasks pnr_1] -to_action $action
    puts "SOC150_NPU1_${action}_DONE"
    save_project
}
puts SOC150_NPU1_REPORTS_DONE
save_project
exit
