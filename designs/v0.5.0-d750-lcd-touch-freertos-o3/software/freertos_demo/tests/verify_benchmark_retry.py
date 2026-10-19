"""Exercise production retry policy with injected time/CRC observations.

Only the RISC-V cycle reader is replaced in a generated host copy. The
canonical algorithm is stubbed here; real algorithm CRCs are checked on board.
"""
from pathlib import Path
import hashlib, json, os, subprocess, sys

demo = Path(__file__).resolve().parents[1]
out = Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=False)
source = demo / 'benchmark/core_portme.c'
original = source.read_text()
begin = original.index('static uint64_t cycle64(void)')
end = original.index('\nCORE_TICKS get_time', begin)
generated = original[:begin] + 'void start_time(void) {}\nvoid stop_time(void) {}\n' + original[end:]
(out / 'core_portme_host.c').write_text(generated)
harness = r'''
#include <assert.h>
#include <stdio.h>
#define configCPU_CLOCK_HZ 200000000u
#define configASSERT(x) assert(x)
#include "core_portme_host.c"
static unsigned calls, short_count, invalid_crc, no_validated, zero_time, bad_irq;
static uint64_t elapsed = 3000000000ull;
static uint32_t iterations = 2000;
void console_lock(void) {} void console_unlock(void) {}
void console_puts(const char *s) {(void)s;}
void console_puthex32(uint32_t x) {(void)x;}
int xingshu_coremark_main(void) {
    if (!calls) assert(seed4_volatile == 0);
    else {
        uint64_t previous = zero_time ? 0 : 1858000000ull;
        assert(seed4_volatile == (ee_s32)(((uint64_t)iterations * 200000000u * 15u + previous - 1u) / previous));
    }
    ++calls;
    observed.iterations = iterations;
    observed.seed_crc = seed1_volatile ? 0x18f2 : 0xe9f5;
    observed.list_crc = seed1_volatile ? 0xe3c1 : 0xe714;
    observed.matrix_crc = seed1_volatile ? 0x0747 : 0x1fd7;
    observed.state_crc = seed1_volatile ? 0x8d84 : 0x8e3a;
    if (invalid_crc) observed.list_crc ^= 1;
    begin_cycles = 0;
    end_cycles = zero_time ? 0 : calls <= short_count ? 1858000000ull : elapsed;
    errors = end_cycles < 2000000000ull;
    validated = !errors && !no_validated;
    ++timed_windows;
    if (bad_irq) irq_enabled_ok=0;
    return 0;
}
static benchmark_run_t run(unsigned shorts, unsigned bad, unsigned validation) {
    benchmark_run_t r;
    calls = 0; short_count = shorts; invalid_crc = bad;
    benchmark_core_run(validation, &r); return r;
}
int main(void) {
    benchmark_run_t r;
    r = run(0,0,0); assert(calls==1 && r.crc_ok && !r.time_retries);
    assert(r.rate_milli == 133333u && r.per_mhz_milli == 666u);
    r = run(1,0,1); assert(calls==2 && r.crc_ok && r.time_retries==1 && r.seed_crc==0x18f2);
    r = run(2,0,0); assert(calls==3 && r.crc_ok && r.time_retries==2);
    r = run(3,0,1); assert(calls==3 && !r.crc_ok && !r.rate_milli && r.time_retries==2);
    r = run(1,1,0); assert(calls==1 && !r.crc_ok && !r.time_retries);
    zero_time=1; r=run(1,0,0); assert(calls==1 && !r.crc_ok); zero_time=0;
    no_validated=1; r=run(0,0,0); assert(calls==1 && !r.crc_ok); no_validated=0;
    iterations=50000000; r=run(1,0,0); assert(calls==1 && !r.crc_ok);
    iterations=2000; r=run(0,0,1); assert(calls==1 && r.crc_ok && !r.time_retries);
    bad_irq=1; r=run(0,0,0); assert(!r.crc_ok&&!r.rate_milli&&!r.irq_enabled_ok); bad_irq=0;
    elapsed=5000000000ull; iterations=11000; r=run(0,0,0);
    assert(r.crc_ok&&r.rate_milli==440000u&&r.per_mhz_milli==2200u&&r.cycles>UINT32_MAX);
    puts("BENCHMARK_RETRY_HOST_PASS cases=11; injected timing, not FPGA scores");
    return 0;
}
'''
(out / 'retry_test.c').write_text(harness)
env = os.environ.copy(); env['PATH'] = 'C:/msys64/ucrt64/bin;' + env['PATH']
command = ['C:/msys64/ucrt64/bin/gcc.exe', '-std=c11', '-Os',
           '-I', str(demo/'tests/host_stubs'), '-I', str(demo/'benchmark'),
           '-I', str(demo/'benchmark/coremark'), '-I', str(demo/'app'),
           str(out/'retry_test.c'), '-o', str(out/'retry_test.exe')]
p = subprocess.run(command, capture_output=True, text=True, env=env, timeout=60)
(out/'compile.log').write_text(p.stdout+p.stderr); assert p.returncode==0, p.stderr
p = subprocess.run([str(out/'retry_test.exe')], capture_output=True, text=True, env=env, timeout=10)
(out/'test.log').write_text(p.stdout+p.stderr); assert p.returncode==0, p.stdout+p.stderr
(out/'RESULT.json').write_text(json.dumps(dict(status='PASS',cases=11,
    source_sha256=hashlib.sha256(source.read_bytes()).hexdigest(),
    scope='Production retry policy, injected canonical observations and cycles; no FPGA score'), indent=2))
print(p.stdout)
