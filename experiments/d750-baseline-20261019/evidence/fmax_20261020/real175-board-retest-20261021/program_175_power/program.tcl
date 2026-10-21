cfg_connect -ip 127.0.0.1 -port 65420
cfg_scan_chain
cfg_assign_file -file {E:/PDS_CPU/experiments/d750_real175_board_20261021/d750_real175_board_20261021.sbit} -device_index 0
cfg_reset_fpga -device_index 0
cfg_program -device_index 0
cfg_disconnect
puts "D750_VOLATILE_DONE"
exit 0
