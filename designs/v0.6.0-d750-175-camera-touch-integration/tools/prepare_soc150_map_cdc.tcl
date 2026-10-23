# UG990002 p104: SCF timing constraints apply at dev_map, without resynthesis.
if {![info exists ::env(D750_SOC_CANDIDATE)]} {
    error "Set D750_SOC_CANDIDATE to a frozen candidate directory"
}
set candidate [file normalize $::env(D750_SOC_CANDIDATE)]
set scf [file join $candidate soc150_cdc_review.scf]
if {![file exists [file join $candidate INPUT_MANIFEST.json]] || ![file exists $scf] || ![file exists [file join $candidate CDC_SCF_ENDPOINTS.json]]} {
    error "Frozen manifest or generated exact-endpoint SCF audit missing"
}
open_project [file join $candidate SOC150_NPU1.pds]
set_option max_threads 16
set constraint_sources [list $scf]
set protocol_io [file join $candidate soc_protocol_io.scf]
if {[file exists $protocol_io]} {
    if {![file exists [file join $candidate PROTOCOL_IO_BOUNDS.json]]} {
        error "Protocol IO bounds need their matching review metadata"
    }
    lappend constraint_sources $protocol_io
}
set io_scf [file join $candidate soc_hdmi_io_review.scf]
if {[file exists $io_scf]} {
    error "Rejected HDMI SCF present: define forwarded clock and its asynchronous group in the initial FDC before synthesis"
}
# PDS accepts one SCF only; a second add_constraint silently replaces the first.
set combined [file join $candidate soc_combined_review.scf]
set stream [open $combined w]
foreach source $constraint_sources {
    set input [open $source r]
    puts $stream "# Source: [file tail $source]"
    puts $stream [read $input]
    close $input
}
close $stream
add_constraint $combined
set_option -options {override_pcf TRUE} [get_actions dev_map -of_objects [get_tasks pnr_1]]
save_project
dev_map -force_to_run -override_pcf TRUE -input_db_file [file join $candidate prj_tasks syn_1 synthesize d750_b044_lcd_touch_integration_syn.adf]
save_project
set pcf [file join $candidate prj_tasks pnr_1 device_map d750_b044_lcd_touch_integration.pcf]
if {![file exists $pcf] || [file size $pcf] == 0} {
    error "Device mapping did not produce valid physical constraints"
}
set marker [open [file join $candidate CDC_MAP_APPLIED.txt] w]
puts $marker "Combined SCF loaded during device mapping: $constraint_sources. Check collection warnings before P&R and audit STA after P&R."
close $marker
puts SOC150_CDC_MAP_PREPARED
exit
