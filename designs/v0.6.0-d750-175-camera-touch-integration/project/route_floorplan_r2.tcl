open_project {E:/PDS_test_project/d750_lcd_touch/project/D750_LCD_TOUCH.pds}
set_option max_threads 8
set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 3 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal optimize_routing_recovery true} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 100 fix_hold_violation_threshold_for_clk_tree 50} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
dev_map -force_to_run -input_db_file {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/syn_1/synthesize/colorbar2hdmi_ddr_test_syn.adf} -override_pcf TRUE
save_project
puts [exec {C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe} {E:/PDS_test_project/d750_lcd_touch/tools/check_floorplan_r2.py} map --pcf {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test.pcf} --output {E:/PDS_test_project/d750_lcd_touch/evidence/floorplan_r2/MAP_CHECK.json}]
foreach action {place route route_optimize report_timing} {
    if {$action eq "report_timing"} {
        set_option -options {max_path 1000 nworst 1 report_max_skew true report_exception true} [get_actions report_timing -of_objects [get_tasks pnr_1]]
    }
    array set dbnames {place map route plc route_optimize route report_timing pnr}
    if {$action eq "place"} {
        place -force_to_run -input_db_file {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test_map.adf} -gplace_seed 3
    } else {
        set input_db [file join [pwd] prj_tasks pnr_1 place_route colorbar2hdmi_ddr_test_$dbnames($action).adf]
        $action -force_to_run -input_db_file $input_db
    }
    puts "D750_LCD_${action}_DONE"
    save_project
}
generate_constraint -file {E:/PDS_test_project/d750_lcd_touch/evidence/floorplan_r2/placed.pcf} -db {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf}
generate_constraint -file {E:/PDS_test_project/d750_lcd_touch/evidence/floorplan_r2/placed_ddr_region.fdc} -db {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf} -module_inst {u_ddr3_ip/u_ddrphy_top} -region
puts [exec {C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe} {E:/PDS_test_project/d750_lcd_touch/tools/check_floorplan_r2.py} placed --pcf {E:/PDS_test_project/d750_lcd_touch/evidence/floorplan_r2/placed.pcf} --ddr-region {E:/PDS_test_project/d750_lcd_touch/evidence/floorplan_r2/placed_ddr_region.fdc} --output {E:/PDS_test_project/d750_lcd_touch/evidence/floorplan_r2/PLACED_CHECK.json}]
puts D750_LCD_ROUTED_REPORTS_DONE
save_project
exit
