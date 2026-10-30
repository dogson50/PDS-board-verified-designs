open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1/implementation_r1/capacity_soc.pds}
puts "ROUTE_OPTIONS [get_option [get_actions route -of_objects [get_tasks pnr_1]]]"
open_design -action place
foreach name {save_constraints export_timing_constraint report_option route close_design} {
 if {[llength [info commands $name]]} {help $name}
}
puts "CLOSURE_DESIGN_COMMANDS [lsort [info commands *design*]]"
puts "CLOSURE_PCF_COMMANDS [lsort [info commands *pcf*]]"
puts "CLOSURE_MAPPED_HELP2_COMPLETE"
exit
