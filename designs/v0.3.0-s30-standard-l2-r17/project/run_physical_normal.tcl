open_project {E:/PDS_CPU/L2_R17_COMBINED_SYNTH/S30_L2_R17_COMBINED.pds}
set_option max_threads 16
puts "R17_NORMAL_SEED4_OPENED"
set_option -options {route_mode normal} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 4 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 0 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]

launch_tasks [get_tasks {pnr_1}] -to_action place
wait_on_tasks [get_tasks {pnr_1}] -to_action place
puts "NORMAL_R17_SEED4_PLACE_DONE"
launch_tasks [get_tasks {pnr_1}] -to_action route
wait_on_tasks [get_tasks {pnr_1}] -to_action route
puts "NORMAL_R17_SEED4_ROUTE_DONE"
launch_tasks [get_tasks {pnr_1}] -to_action route_optimize
wait_on_tasks [get_tasks {pnr_1}] -to_action route_optimize
puts "NORMAL_R17_SEED4_ROUTE_OPT_DONE"
set_option -options {nworst 1 max_path 1000 report_max_skew true report_exception true} [get_actions report_timing -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks {pnr_1}] -to_action report_timing
wait_on_tasks [get_tasks {pnr_1}] -to_action report_timing
puts "NORMAL_R17_SEED4_TIMING_DONE"
launch_tasks [get_tasks {pnr_1}] -to_action gen_bit_stream
wait_on_tasks [get_tasks {pnr_1}] -to_action gen_bit_stream
puts "NORMAL_R17_SEED4_BITSTREAM_DONE"
save_project
