"""Make ModelSim's stop-on-finish mode return failure on fatal or missing PASS."""


def result_gate(marker, completion_file):
    path = str(completion_file).replace('\\', '/')
    return ('set gate_code [catch {run -all; set f [open {' + path + '} r]; '
            'set body [read $f]; close $f; '
            'if {[string trim $body] ne {' + marker + '}} {error {RESULT_GATE_FAIL}}'
            '} gate_message]; if {$gate_code} {puts $gate_message; quit -code 1}; quit -code 0')
