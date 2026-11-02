set rc [catch {
cfg_connect -ip 127.0.0.1 -port 65420
cfg_scan_chain
} err]
catch {cfg_disconnect}
if {$rc != 0} {puts stderr $err;exit 1}
puts V06_POST_PROGRAM_SCAN_DONE
flush stdout
flush stderr
exit 0
