open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1/implementation_r1/capacity_soc.pds}
open_design -action place
foreach name {save_adif export_timing_constraint report_option route} {help $name}
puts "CLOSURE_DB_COMMANDS [lsort [info commands *adif*]]"
puts "CLOSURE_SAVE_COMMANDS [lsort [info commands *save*]]"
report_option [get_actions route -of_objects [get_tasks pnr_1]]
puts "CLOSURE_MAPPED_HELP_COMPLETE"
exit
