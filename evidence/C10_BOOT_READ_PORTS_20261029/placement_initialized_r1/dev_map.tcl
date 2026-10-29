open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1/soc_synth_initialized_r1/capacity_soc.pds}
set_option max_threads 16
set_option -options {input_db_file {A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1/soc_synth_initialized_r1/prj_tasks/syn_1/synthesize/d750_b044_lcd_touch_integration_syn.adf} override_pcf true} [get_actions dev_map -of_objects [get_tasks pnr_1]]
set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set started [clock seconds]
launch_tasks [get_tasks pnr_1] -to_action dev_map
set wait_code [catch {wait_on_tasks [get_tasks pnr_1] -to_action dev_map -timeout 6} wait_message]
puts "DIAGNOSTIC_WAIT stage=dev_map code=$wait_code elapsed=[expr {[clock seconds]-$started}] message=$wait_message"
set stop_code [catch {stop_flow -all} stop_message]
puts "DIAGNOSTIC_STOP code=$stop_code message=$stop_message"
save_project
exit
