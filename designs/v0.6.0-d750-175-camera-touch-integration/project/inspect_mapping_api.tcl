open_project {E:/PDS_test_project/d750_lcd_touch/project/D750_LCD_TOUCH.pds}
set_option max_threads 8
open_design -help
dump_cells -help
get_cells -help
get_property -help
generate_constraint -file {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/parent_wrdata_net_route.pcf} -db {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/parent/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf} -net_name {u_ddr3_ip/u_ddrphy_top/phy_wrdata_en[0]} -type fixed_route
generate_constraint -file {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/cpu_region.fdc} -db {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/integrated_seed3/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf} -module_inst {u_cpu_ddr_storage/u_cpu} -region
generate_constraint -file {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/irq_region.fdc} -db {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/integrated_seed3/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf} -module_inst {u_cpu_ddr_storage/u_irq_controller} -region
generate_constraint -file {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/timer_region.fdc} -db {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/integrated_seed3/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf} -module_inst {u_cpu_ddr_storage/u_peripherals/u_machine_timer} -region
puts D750_LCD_INSPECT_DONE
exit
