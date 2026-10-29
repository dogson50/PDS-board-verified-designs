open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1/soc_synth_initialized_r1/capacity_soc.pds}
set_option max_threads 8
open_design -action place
set net_name {g_npu.u_npu_endpoint/engine/shared/compute/N34513}
set code [catch {generate_constraint -file {A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1/placement_initialized_r1/capture_net_inspection/capture_net_region.pcf} -reg_net $net_name} message]
puts "CAPTURE_NET_REGION code=$code message=$message"
set code [catch {generate_constraint -file {A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1/placement_initialized_r1/capture_net_inspection/capture_net_logic.pcf} -logic -detail -reg_net $net_name} message]
puts "CAPTURE_NET_LOGIC code=$code message=$message"

puts "READONLY_INSPECTION_COMPLETE_NO_SAVE_NO_ROUTE"
exit
