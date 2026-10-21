cfg_connect -ip 127.0.0.1 -port 65420
cfg_scan_chain
cfg_assign_file -file {C:/Users/xj_desktop/npu125_seed3/candidate.sbit} -device_index 0
cfg_reset_fpga -device_index 0
cfg_program -device_index 0
cfg_disconnect
puts "C09_B044_R12_VOLATILE_DONE"
exit 0
