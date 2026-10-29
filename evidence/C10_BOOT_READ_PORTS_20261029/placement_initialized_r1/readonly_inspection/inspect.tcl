open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1/soc_synth_initialized_r1/capacity_soc.pds}
set_option max_threads 8
open_design -action place
foreach kind {APM DRM} {
    set code [catch {generate_constraint -file [file join {A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1/placement_initialized_r1/readonly_inspection} placed_$kind.pcf] -dev_unit $kind} message]
    puts "MACRO_EXPORT kind=$kind code=$code message=$message"
}
puts "PLACED_PATHS_BEGIN"
set code [catch {report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew} message]
puts "PLACED_PATHS_END code=$code message=$message"
puts "READONLY_INSPECTION_COMPLETE_NO_SAVE_NO_ROUTE"
exit
