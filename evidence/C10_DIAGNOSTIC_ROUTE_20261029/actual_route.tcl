open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/diagnostic_route_r1/capacity_soc.pds}
set_option max_threads 16
set_option -options {input_db_file {A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/diagnostic_route_r1/prj_tasks/pnr_1/device_map/d750_b044_lcd_touch_integration_map.adf} input_place_db_file {A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/diagnostic_route_r1/prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_plc.adf}} [get_actions route -of_objects [get_tasks pnr_1]]
set started [clock seconds]
launch_tasks [get_tasks pnr_1] -to_action route
for {set minute 1} {$minute <= 40} {incr minute} {
    set wait_code [catch {wait_on_tasks [get_tasks pnr_1] -to_action route -timeout 1} message]
    puts "ROUTE_BUDGET minute=$minute elapsed=[expr {[clock seconds]-$started}] code=$wait_code message=$message"
    flush stdout
    if {[file exists {A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/diagnostic_route_r1/STOP_REQUESTED}]} {puts "ROUTE_STOP_REQUESTED"; break}
    if {$wait_code == 0} {break}
}
set stop_code [catch {stop_flow -all} stop_message]
puts "ROUTE_NATIVE_STOP code=$stop_code message=$stop_message"
save_project
exit
