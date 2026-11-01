open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/rc2_offline_delivery_20261102/bitgen_r1/rc2_bitgen.pds}
set_option max_threads 4
set rc [catch {
gen_bit_stream -of_flow pnr_1 -input_db_file {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/rc2_offline_delivery_20261102/bitgen_r1/d750_b044_lcd_touch_integration_pnr.adf} -create_bit_file TRUE -write_drm_data TRUE -disable_cyclic_redundancy_checking FALSE
} message]
puts "RC2_OFFLINE_BITGEN rc=$rc message=$message"
if {$rc} {exit 1}
puts "RC2_OFFLINE_BITGEN_COMPLETE"
exit 0
