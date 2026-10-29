# Read-only command capability discovery; no design or flow is opened.
foreach command {report_path_timing generate_constraint place get_property} {
    puts "COMMAND_HELP_BEGIN $command"
    catch {$command -help} message
    puts $message
    puts "COMMAND_HELP_END $command"
}
exit
