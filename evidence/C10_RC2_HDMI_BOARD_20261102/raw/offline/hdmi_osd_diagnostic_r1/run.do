onerror {quit -f -code 2}
onbreak {if {[file exists qualification.done]} {quit -f -code 0} else {quit -f -code 3}}
run -all
quit -f -code 4
