open_project {E:/PDS_test_project/d750_lcd_touch/project/D750_LCD_TOUCH.pds}
set_option max_threads 8
remove_constraint {E:/PDS_test_project/d750_lcd_touch/project/D635_GSHARE_DECONGESTION.fdc}
remove_constraint {E:/PDS_test_project/d750_lcd_touch/project/stable_floorplan.fdc}
add_constraint {E:/PDS_test_project/d750_lcd_touch/project/stable_floorplan_r2.fdc}
save_project
compile -force_to_run
set_option -options {top_module colorbar2hdmi_ddr_test top_library work} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 1000 nworst 1 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
synthesize -ads -force_to_run -input_db_file {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/syn_1/compile/colorbar2hdmi_ddr_test_comp.adf}
save_project
puts D750_LCD_SYNTH_DONE
exit
