create_project {A:/PDS-D750-p125-c10-uppersppf-lut16-20261029/pds-lut16/upper_sppf.pds} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 4
add_design {A:/PDS-D750-p125-c10-uppersppf-lut16-20261029/p125_upper_sppf_storage_pool_lut16.sv} -library work
set_option -options {top_module p125_upper_sppf_storage_pool top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
launch_tasks [get_tasks syn_1] -to_action compile
wait_on_tasks [get_tasks syn_1] -to_action compile
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize
save_project
exit