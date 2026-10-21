open_project {E:/PDS_test_project/d750_lcd_touch/project/D750_LCD_TOUCH.pds}
set_option max_threads 8
puts "PDS_AVAILABLE_COMMANDS [lsort [info commands]]"
set rc [catch {generate_constraint -file {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/current_probe.pcf} -db {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf}} err]
puts "CURRENT_EXPORT_RC=$rc MESSAGE=$err"
puts D750_LCD_INSPECT_DONE
exit
