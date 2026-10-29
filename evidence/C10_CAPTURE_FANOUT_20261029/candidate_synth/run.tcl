create_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/candidate_synth/compute.pds} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
add_design {A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/candidate_synth/P125AdaptiveCompute.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/bbl_mac2_s8_exact.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/bbl_mac2_s8_apm.sv} -library work
add_constraint {A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/candidate_synth/compute.fdc}
set_option -options {top_module P125AdaptiveCompute top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
set code [catch {wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 10} message]
puts "CAPTURE_FANOUT_WAIT code=$code message=$message"
catch {stop_flow -all} message
save_project
exit
