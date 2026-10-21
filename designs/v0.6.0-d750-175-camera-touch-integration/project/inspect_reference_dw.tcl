open_project {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/parent/D715_D635_CPU170_BUS170_NPU0_CONTROL.pds}
set_option max_threads 8
open_dw -help
open_dw -action route_optimize -shell_mode -file {E:/PDS_test_project/d750_lcd_touch/project/dw_export_parent.tcl} -serial_execution
puts D750_LCD_INSPECT_DONE
exit
