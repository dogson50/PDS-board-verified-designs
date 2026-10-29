# Read-only export of the existing fanout128 placement. No flow or save.
set out {A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/read_only_physical_exports}
file mkdir $out
open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/soc_synth_initialized/capacity_soc.pds}
set_option max_threads 8
open_design -action place
foreach kind {APM DRM} {
    generate_constraint -file [file join $out placed_$kind.pcf] -dev_unit $kind -detail
}
foreach module {u_dma g_npu.u_npu_endpoint/engine/shared/compute g_npu.u_npu_endpoint/engine/chain_writer} {
    set label [string map {/ _ . _} $module]
    generate_constraint -file [file join $out logic_$label.pcf] -logic -detail -module_inst $module
}
puts "READONLY_HOTSPOT_EXPORT_COMPLETE_NO_FLOW_NO_SAVE"
exit
