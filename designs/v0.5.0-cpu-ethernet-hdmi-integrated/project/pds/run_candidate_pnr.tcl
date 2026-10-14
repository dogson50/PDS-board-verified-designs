# PDS 2025.2 candidate build for B044 + C09 integration.
# Generated source list is relative to this project copy; no parent build cache is used.
set candidate_dir [file normalize [file dirname [info script]]]
set project_dir [file normalize [file join $candidate_dir ..]]
set build_dir [file join $project_dir pds_build]
if {[info exists ::env(CANDIDATE_BUILD_NAME)]} {set build_dir [file join $project_dir $::env(CANDIDATE_BUILD_NAME)]}
file mkdir $build_dir
file copy -force [file join $project_dir snapshot source soc boot_image.memh] [file join $build_dir boot_image.memh]
cd $build_dir
create_project [file join $build_dir C09_B044_INTEGRATED.pds] -project_type rtl -force -syn_tool ads -in_process
# Use all logical CPUs available to the PDS worker pool, capped at 16 to
# match the validated C09 run and the board build memory budget.
set_option max_threads 16
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
source [file join $candidate_dir add_candidate_sources.tcl]
add_constraint [file join $project_dir .. constraints main200.fdc]
add_constraint [file join $project_dir .. constraints sd_placement.fdc]
add_constraint [file join $project_dir .. constraints ethernet.fdc]
compile -top_module c09_b044_integrated_top -verilog_standard SystemVerilog -include_path [list [file join $project_dir snapshot source cpu core] [file join $project_dir snapshot source ethernet_b044] [file join $project_dir snapshot source soc]]
set_option -options {top_module {c09_b044_integrated_top} top_library {work}} [get_filesets design_1]
synthesize -ads -max_path 1000 -nworst 1
save_project
# Run only after compile succeeds; each action is kept as a separate checkpoint.
set_option -options {strategy 0} [get_tasks pnr_1]
set pnr_seed 1
if {[info exists ::env(PNR_SEED)]} {set pnr_seed $::env(PNR_SEED)}
set_option -options [list gplace_seed $pnr_seed gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream true] [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 0 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal} [get_actions route -of_objects [get_tasks pnr_1]]
foreach action {dev_map place route route_optimize report_timing gen_bit_stream} {
    if {$action == "report_timing"} {
        set_option -options {nworst 1 max_path 1000 report_max_skew true report_exception true} [get_actions report_timing -of_objects [get_tasks pnr_1]]
    }
    launch_tasks [get_tasks pnr_1] -to_action $action
    wait_on_tasks [get_tasks pnr_1] -to_action $action
    puts "C09_B044_${action}_DONE"
    save_project
}
puts "C09_B044_BITSTREAM_DONE"
