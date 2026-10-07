# Reproducible full PDS implementation flow for the current SoC demo.
# The project file supplies the registered RTL/IP/FDC inputs; this script only
# drives the synthesis, P&R, timing report and bitstream actions.
set_option max_threads 0
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option -options { top_module {colorbar2hdmi_ddr_test} top_library {work}} [get_filesets design_1]

launch_tasks [get_tasks {syn_1}] -to_action compile
wait_on_tasks [get_tasks {syn_1}] -to_action compile
launch_tasks [get_tasks {syn_1}] -to_action synthesize
wait_on_tasks [get_tasks {syn_1}] -to_action synthesize

launch_tasks [get_tasks {pnr_1}] -to_action dev_map
wait_on_tasks [get_tasks {pnr_1}] -to_action dev_map
set_option -options { dispose_dram_prior {Disable} dispose_carrychain_prior {Disable}} [get_actions place -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks {pnr_1}] -to_action place
wait_on_tasks [get_tasks {pnr_1}] -to_action place
launch_tasks [get_tasks {pnr_1}] -to_action route
wait_on_tasks [get_tasks {pnr_1}] -to_action route
launch_tasks [get_tasks {pnr_1}] -to_action route_optimize
wait_on_tasks [get_tasks {pnr_1}] -to_action route_optimize
launch_tasks [get_tasks {pnr_1}] -to_action report_timing
wait_on_tasks [get_tasks {pnr_1}] -to_action report_timing
launch_tasks [get_tasks {pnr_1}] -to_action gen_bit_stream
wait_on_tasks [get_tasks {pnr_1}] -to_action gen_bit_stream
puts "SOC_DEMO_BITSTREAM_DONE"
