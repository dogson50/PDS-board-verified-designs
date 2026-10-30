puts "CLOSURE_CONSTRAINT_IO_HELP"
foreach pattern {*design* *constraint* *action* *option* *save* *write*} {
 puts "COMMANDS $pattern [lsort [info commands $pattern]]"
}
foreach name {save_design export_design write_design export_timing_constraint import_timing_constraint read_constraint get_options list_options list_property report_property get_property set_option launch_tasks} {
 if {[llength [info commands $name]]} {help $name}
}
exit
