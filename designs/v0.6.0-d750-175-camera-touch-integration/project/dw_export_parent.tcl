generate_constraint -help
generate_constraint -file {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/parent_placement.pcf}
generate_constraint -file {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/parent_groups.fdc} -group -detail -logic
generate_constraint -file {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/parent_ddr_region.fdc} -module_inst {u_ddr3_ip/u_ddrphy_top} -region
generate_constraint -file {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/parent_ddr_fixed_route.pcf} -module_inst {u_ddr3_ip/u_ddrphy_top} -type fixed_route
puts D750_LCD_PARENT_PLACEMENT_EXPORTED
puts D750_LCD_INSPECT_DONE
exit
