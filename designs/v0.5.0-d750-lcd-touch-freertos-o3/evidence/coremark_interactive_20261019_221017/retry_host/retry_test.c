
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
