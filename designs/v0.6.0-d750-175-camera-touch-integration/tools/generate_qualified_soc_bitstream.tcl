# Reuse the qualified routed DB; do not repeat synthesis or place/route.
set candidate [file normalize $::env(D750_SOC_CANDIDATE)]
set qualification [file join $candidate TIMING_COVERAGE_REVIEW.json]
set handle [open $qualification r]
set review [read $handle]
close $handle
if {![regexp {"status"\s*:\s*"PASS"} $review]} {
    error "Routed timing coverage has not been qualified"
}
set routed [file join $candidate prj_tasks pnr_1 place_route d750_b044_lcd_touch_integration_pnr.adf]
if {![file exists $routed]} {error "Missing qualified routed checkpoint"}
open_project [file join $candidate SOC150_NPU1.pds]
set_option max_threads 16
set_option -options [list input_db_file $routed] [get_actions gen_bit_stream -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks pnr_1] -to_action gen_bit_stream
wait_on_tasks [get_tasks pnr_1] -to_action gen_bit_stream
save_project
puts SOC125_QUALIFIED_BITSTREAM_DONE
exit
