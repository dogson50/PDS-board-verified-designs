open_project {E:/PDS_test_project/d750_lcd_touch/project/D750_LCD_TOUCH.pds}
set_option max_threads 8
add_constraint {E:/PDS_test_project/d750_lcd_touch/project/stable_floorplan.fdc}
dev_map -force_to_run -input_db_file {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/syn_1/synthesize/colorbar2hdmi_ddr_test_syn.adf} -override_pcf TRUE
save_project
puts D750_LCD_FLOORPLAN_MAP_DONE
puts D750_LCD_INSPECT_DONE
exit
