open_project {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/C09_NPU0_SOC.pds}
set_option max_threads 16

set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 1 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 0 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal} [get_actions route -of_objects [get_tasks pnr_1]]
foreach action {dev_map place route route_optimize report_timing gen_bit_stream} {
    if {$action == "report_timing"} {
        set_option -options {nworst 1 max_path 1000 report_max_skew true report_exception true} [get_actions report_timing -of_objects [get_tasks pnr_1]]
    }
    launch_tasks [get_tasks pnr_1] -to_action $action
    wait_on_tasks [get_tasks pnr_1] -to_action $action
    puts "C09_NPU0_${action}_DONE"
    save_project
}
puts "C09_NPU0_BIT_DONE"
