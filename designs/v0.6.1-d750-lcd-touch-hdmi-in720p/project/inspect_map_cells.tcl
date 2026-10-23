open_project {E:/PDS_test_project/d750_lcd_touch/project/D750_LCD_TOUCH.pds}
set_option max_threads 8
open_design -action [get_actions dev_map -of_objects [get_tasks pnr_1]] -shell_mode -file {E:/PDS_test_project/d750_lcd_touch/project/dump_map_cells.tcl}
puts D750_LCD_INSPECT_DONE
exit
