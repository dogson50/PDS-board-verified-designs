set rc [catch {
cfg_connect -ip 127.0.0.1 -port 65420
cfg_scan_chain
} err]
catch {cfg_disconnect}
if {$rc != 0} {puts stderr $err;exit 1}
puts HEALTH_SCAN_COMPLETE
flush stdout
exit 0
