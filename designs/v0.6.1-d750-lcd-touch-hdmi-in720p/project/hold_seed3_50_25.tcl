open_project {E:/PDS_test_project/d750_lcd_touch/project/D750_LCD_TOUCH.pds}
set_option max_threads 8
set_option -options {gplace_seed 3} [get_actions pnr -of_objects [get_tasks pnr_1]]
route_optimize -force_to_run -input_db_file {E:/PDS_test_project/d750_lcd_touch/evidence/pds_route_20261019_185812/frozen_input_route.adf} -fix_hold_violation_in_route TRUE -fix_hold_violation_threshold_for_clock_path_cross_srb 50 -fix_hold_violation_threshold_for_clk_tree 25
save_project
set_option -options {max_path 1000 nworst 1 report_max_skew true report_exception true} [get_actions report_timing -of_objects [get_tasks pnr_1]]
report_timing -force_to_run -input_db_file {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf}
save_project
puts D750_LCD_ROUTED_REPORTS_DONE
exit
