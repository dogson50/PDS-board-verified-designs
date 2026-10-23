open_project {D:/PDS_FPGA_COM/hdmi_in2out/fusion_work/project/D750_LCD_TOUCH.pds}
set_option max_threads 8
gen_bit_stream -force_to_run -input_db_file {D:/PDS_FPGA_COM/hdmi_in2out/fusion_work/project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf}
save_project
puts D750_LCD_BIT_DONE
exit
