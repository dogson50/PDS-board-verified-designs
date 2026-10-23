open_project {E:/PDS_test_project/d750_lcd_touch/project/D750_LCD_TOUCH.pds}
set_option max_threads 8
gen_bit_stream -force_to_run -input_db_file {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf}
save_project
puts D750_LCD_BIT_DONE
exit
