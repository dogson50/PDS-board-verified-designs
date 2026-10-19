open_project {E:/PDS_test_project/d750_lcd_touch/project/D750_LCD_TOUCH.pds}
set_option max_threads 8
dump_cells -input_db {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test_map.adf} -type gopLUT6Q -output_file {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/map_lut6q_cells.txt}
dump_cells -input_db {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test_map.adf} -type all -output_file {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/map_all_cells.txt}
puts D750_LCD_INSPECT_DONE
exit
