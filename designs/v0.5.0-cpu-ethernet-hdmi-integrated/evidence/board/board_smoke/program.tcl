cfg_connect -ip 127.0.0.1 -port 65420
cfg_scan_chain
cfg_assign_file -file {E:/PDS_CPU/handoff_20261009/work/c09_b044_r12_20261014_2036/candidate.sbit} -device_index 0
cfg_reset_fpga -device_index 0
cfg_program -device_index 0
cfg_disconnect
puts "C09_B044_R12_VOLATILE_DONE"
exit 0
