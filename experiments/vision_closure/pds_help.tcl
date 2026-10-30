puts "CLOSURE_HELP_BEGIN"
foreach name {open_design read_fdc read_sdc read_constraint add_constraint update_timing report_path_timing get_pins get_cells get_clocks set_max_delay set_min_delay set_false_path set_multicycle_path reset_path reset_timing} {
    puts "COMMAND $name [info commands $name]"
    if {[llength [info commands $name]]} {catch {help $name} result; puts $result}
}
puts "CLOSURE_HELP_END"
exit
