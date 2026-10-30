open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1/implementation_r1/capacity_soc.pds}
foreach name {export_timing_constraint route route_optimize report_option add_constraint} {
 puts "INTERFACE $name [help $name]"
}
puts "ROUTE_OPTIONS [report_option [get_actions route -of_objects [get_tasks pnr_1]]]"
puts "OPTIMIZE_OPTIONS [report_option [get_actions route_optimize -of_objects [get_tasks pnr_1]]]"
puts "CLOSURE_INTERFACE_COMPLETE"
exit
