# C09 CoreMark long timer review

The permitted core_portme.c/h port uses 64-bit CORE_TICKS. Both mcycle and
minstret reads use high/low/high retry. get_time subtracts unsigned 64-bit
cycle snapshots; no 32-bit masking or integer-second truncation is used.
time_in_secs converts ticks to double and divides by nominal 200000000 Hz.
The independent Windows QPC/UART witness bounds the actual clock; this is
not a calibrated laboratory frequency measurement. Every run exceeds 10 s
even at the measured maximum clock. All benchmark windows cross a low-word
wrap, and the witness spans more than 2^32 increments.

The unchanged upstream core_main.c prints Total ticks using RV32 unsigned
long, truncating only that display. The extra CM_COUNTERS full 16-hex-digit
field is the authoritative tick record. Seconds and Iterations/Sec use the
full CORE_TICKS and were independently checked against the raw counter.

Timing brackets the unchanged upstream start_time()/iterate()/stop_time()
region. Download, startup, initial setup, CRC verification and UART result
output are outside it. Algorithm-internal initialization remains included.
The timer call/CSR and return overhead inside the cycle bracket is retained,
not subtracted. No workload-specific timing correction is applied.

Retired snapshots surround the cycle snapshots and thus cover a wider
window. Exact same-window retired/IPC/events are NOT COLLECTED. The wider
bracket must not be fed into the project's formal qualification gate as
though it were exact. This omission does not change cycles or the score
formula, but the full project profiling/qualification gate is incomplete.
