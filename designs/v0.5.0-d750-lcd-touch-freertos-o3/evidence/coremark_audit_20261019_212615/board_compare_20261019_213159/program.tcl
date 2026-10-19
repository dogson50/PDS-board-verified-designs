set rc [catch {
cfg_connect -ip 127.0.0.1 -port 65420
cfg_scan_chain
cfg_assign_file -file {E:/PDS_test_project/d750_lcd_touch/D750_LCD_TOUCH.sbit} -device_index 0
cfg_reset_fpga -device_index 0
cfg_program -device_index 0
} err]
catch {cfg_disconnect}
if {$rc != 0} {puts stderr $err;exit 1}
puts XINGSHU_COMPARE_PROGRAM_DONE
exit 0
