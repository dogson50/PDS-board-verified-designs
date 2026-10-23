set f [open {E:/PDS_test_project/d750_lcd_touch/evidence/physical_reference/current_map_cells.txt} w]
puts $f [get_cells -hierarchical *]
close $f
puts D750_LCD_MAP_CELLS_EXPORTED
puts D750_LCD_INSPECT_DONE
exit
