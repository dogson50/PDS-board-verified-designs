# Read-only route capability audit. No task launch or project save.
foreach command {route launch_tasks wait_on_tasks stop_flow} {
 puts "HELP_BEGIN $command"
 catch {$command -help} message
 puts $message
 puts "HELP_END $command"
}
exit
