# Portable PDS input manifest for the B044 + C09 candidate.
# The legacy C09 Ethernet directory is retained in the snapshot for
# provenance, but is intentionally excluded: ethernet_b044 is the sole
# Ethernet implementation instantiated by c09_b044_integrated_top.
if {![info exists project_dir]} {
    set candidate_dir [file normalize [file join [file dirname [info script]] ..]]
    set project_dir $candidate_dir
}
set source_root [file join $project_dir snapshot source]
set ipcore_root [file join $project_dir snapshot ipcore]

proc collect_files {root} {
    set result {}
    foreach p [glob -nocomplain -directory $root *] {
        if {[file isdirectory $p]} {
            set result [concat $result [collect_files $p]]
        } else {
            lappend result $p
        }
    }
    return $result
}

set source_files {}
foreach full [collect_files $source_root] {
    set rel [string map {\\ /} [string range $full [expr {[string length $source_root]+1}] end]]
    set ext [string tolower [file extension $rel]]
    if {$ext ni {.v .sv}} { continue }
    if {[string match {ethernet/*} $rel]} { continue }
    if {[string match {colorbar_gen.sv} $rel]} { continue }
    if {[string match {colorbar2hdmi_ddr_test.sv} $rel]} { continue }
    if {[string match {*axisfix_backup*} $rel]} { continue }
    lappend source_files $full
}
foreach f [lsort -dictionary $source_files] {
    add_design $f -library work
}

# Vendor-generated IP is represented by its PDS IDF descriptor. PDS resolves
# the associated RTL/simulation implementation from the copied IP directory.
set idf_files {}
foreach full [collect_files $ipcore_root] {
    if {[string equal -nocase [file extension $full] {.idf}]} { lappend idf_files $full }
}
foreach f [lsort -dictionary $idf_files] {
    add_design $f -library work
}
