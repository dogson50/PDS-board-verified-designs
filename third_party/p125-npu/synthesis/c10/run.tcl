# Invoke PDS with a build work directory outside the frozen source tree.
set repo [file normalize [file join [file dirname [info script]] ../..]]
set rtl [file join $repo rtl p125_npu_c10_20261028]
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 4
set source_file [open [file join $repo synthesis c10 sources.f] r]
set source_list [split [read $source_file] "\n"]
close $source_file
foreach relative $source_list {
    if {$relative ne ""} { add_design [file join $repo $relative] -library work }
}
file copy -force [file join $rtl silu.mem] [file join [pwd] silu.mem]
file mkdir [file join [pwd] rtl post]
foreach name {cy_exp.mem cy_sigmoid.mem} {
    file copy -force [file join $rtl post $name] [file join [pwd] rtl post $name]
}
add_constraint [file join $repo synthesis c10 module.fdc]
set_option -options {compiler_directives {SYNTHESIS=1}} [get_filesets design_1]
compile -top_module p125_graph74_cpu_endpoint -verilog_standard SystemVerilog -force_to_run
synthesize -ads -fanout_guide 64 -max_path 1000 -nworst 20 -retiming -report_logic_level_distribution
save_project
