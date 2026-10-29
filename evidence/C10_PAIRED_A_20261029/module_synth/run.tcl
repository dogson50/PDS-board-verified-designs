create_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/paired_a_frontend_r1/rev2/module_synth/frontend.pds} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 4
add_design {A:/PDS-D750-p125-c10-integration-20261028/experiments/paired_a_frontend_r1/rev2/module_synth/p125_graph74_frontend.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/third_party/p125-npu/rtl/p125_npu_c10_20261028/p125_post_stream.sv} -library work
add_constraint {A:/PDS-D750-p125-c10-integration-20261028/experiments/paired_a_frontend_r1/rev2/module_synth/frontend.fdc}
set_option -options {top_module p125_graph74_frontend top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
launch_tasks [get_tasks syn_1] -to_action compile
wait_on_tasks [get_tasks syn_1] -to_action compile
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize
save_project
exit