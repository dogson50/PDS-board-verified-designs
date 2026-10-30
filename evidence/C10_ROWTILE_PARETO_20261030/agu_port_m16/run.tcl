create_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_rowtile_pareto/agu_port_m16/module_synth/tile.pds} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
add_design {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_rowtile_pareto/agu_port_m16/module_synth/vision_rowtile.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/third_party/p125-npu/rtl/p125_npu_c10_20261028/bbl_mac2_s8_exact.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/third_party/p125-npu/rtl/p125_npu_c10_20261028/bbl_mac2_s8_apm.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/third_party/p125-npu/rtl/p125_npu_c10_20261028/p125_post_stream.sv} -library work
add_constraint {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_rowtile_pareto/agu_port_m16/module_synth/npu50.fdc}
set_option -options {top_module vision_rowtile top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
if {[catch {wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 9} message]} {
 puts "ROWTILE_MODULE_BUDGET_STOP $message"
 catch {stop_flow -all}
 save_project
 exit 2
}
save_project
exit
