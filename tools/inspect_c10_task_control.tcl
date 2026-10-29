# Capability query only; no project or task is opened.
puts "TASK_COMMANDS [info commands *task*]"
puts "STOP_COMMANDS [info commands *stop*]"
puts "FLOW_COMMANDS [info commands *flow*]"
foreach command {stop_tasks get_task_status get_state get_flows} {
    if {[llength [info commands $command]]} {
        catch {$command -help} message
        puts $message
    }
}
exit
