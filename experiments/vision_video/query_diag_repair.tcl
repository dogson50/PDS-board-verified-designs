open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/rc2_video_diag_r1/capacity_soc.pds}
help get_option
puts "DIAG_ROUTE_OPTIONS=[get_option [get_actions route -of_objects [get_tasks pnr_1]]]"
puts "DIAG_OPTIMIZE_OPTIONS=[get_option [get_actions route_optimize -of_objects [get_tasks pnr_1]]]"
puts "DIAG_COMMANDS=[lsort [info commands *optim*]]"
puts "DIAG_REPAIR_QUERY_COMPLETE"
exit
