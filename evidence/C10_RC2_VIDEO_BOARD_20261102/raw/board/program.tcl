set rc [catch {
cfg_connect -ip 127.0.0.1 -port 65420
cfg_scan_chain
cfg_assign_file -file {C:/Users/xj_desktop/c10_video_diag_authorized_20261102_r1/board_package/rc2_video_diag.sbit} -device_index 0
cfg_reset_fpga -device_index 0
cfg_program -device_index 0
} err]
catch {cfg_disconnect}
if {$rc != 0} {puts stderr $err;exit 1}
puts V06_PROGRAM_DONE
flush stdout
flush stderr
exit 0
