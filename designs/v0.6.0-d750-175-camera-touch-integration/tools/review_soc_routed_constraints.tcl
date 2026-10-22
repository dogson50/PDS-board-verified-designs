# In-memory audit of the routed checkpoint. Never save the reviewed DB as qualified.
set candidate [file normalize $::env(D750_SOC_CANDIDATE)]
open_project [file join $candidate SOC150_NPU1.pds]
set_option max_threads 16
open_design -action route_optimize
foreach channel {aw w ar b r} {
    if {$channel in {aw w ar}} {
        set launch soc_clk_125
        set capture ddrphy_sysclk
    } else {
        set launch ddrphy_sysclk
        set capture soc_clk_125
    }
    set memory [get_cells -hierarchical -regexp "u_ddr_axi_cdc/u_${channel}/u_fifo/mem.*"]
    # Resolve packed names, so the disabled exception matches the loaded DB.
    set_max_delay -datapath_only 8.0 -from $memory -to [get_clocks $capture] -disable
    set_false_path -hold -from $memory -to [get_clocks $capture] -disable
    set write_clocks [get_pins -hierarchical -regexp "u_ddr_axi_cdc/u_${channel}/u_fifo/mem.*/CLK"]
    set_max_delay -datapath_only 8.0 -from $write_clocks -to [get_clocks $capture]
    set_false_path -hold -from $write_clocks -to [get_clocks $capture]
}
report_path_timing -max_path 50 -nworst 1 -report_exception TRUE -report_max_skew
puts SOC_ROUTED_NARROW_CDC_REVIEW_DONE
exit
