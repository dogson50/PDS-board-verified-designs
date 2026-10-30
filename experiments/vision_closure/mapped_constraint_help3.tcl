open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1/implementation_r1/capacity_soc.pds}
help get_option
help report_option
open_design -action place
foreach name {save_constraints export_timing_constraint route close_design} {
 if {[llength [info commands $name]]} {help $name}
}
puts "CLOSURE_DESIGN_COMMANDS [lsort [info commands *design*]]"
puts "CLOSURE_PCF_COMMANDS [lsort [info commands *pcf*]]"
puts "CLOSURE_MAPPED_HELP3_COMPLETE"
exit
