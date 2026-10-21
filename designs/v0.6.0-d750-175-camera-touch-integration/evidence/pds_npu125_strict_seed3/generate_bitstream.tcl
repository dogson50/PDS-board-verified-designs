open_project {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/experiments/npu125_strict_seed3/D750_LCD_TOUCH_NPU125_STRICT_SEED3.pds}
set_option max_threads 16
set_option -options {input_db_file {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/experiments/npu125_strict_seed3/prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_pnr.adf}} [get_actions gen_bit_stream -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks pnr_1] -to_action gen_bit_stream
wait_on_tasks [get_tasks pnr_1] -to_action gen_bit_stream
save_project
puts NPU125_STRICT_SEED3_BITSTREAM_DONE
exit
