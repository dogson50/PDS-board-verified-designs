cfg_connect -ip 127.0.0.1 -port 65420
cfg_scan_chain
cfg_assign_file -file {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/prj_tasks/pnr_1/generate_bitstream/colorbar2hdmi_ddr_test.sbit} -device_index 0
cfg_reset_fpga -device_index 0
cfg_program -device_index 0
cfg_disconnect
puts "C09_NPU0_VOLATILE_DONE"
exit 0
