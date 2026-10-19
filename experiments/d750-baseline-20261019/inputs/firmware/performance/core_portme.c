#include "coremark.h"
#include "console.h"

#define CACHE_TRACE_REG (*(volatile uint32_t *)(uintptr_t)0x10000020u)
static inline void cache_trace(uint32_t code) { CACHE_TRACE_REG = code; }

#if PERFORMANCE_RUN
volatile ee_s32 seed1_volatile = 0;
volatile ee_s32 seed2_volatile = 0;
volatile ee_s32 seed3_volatile = 0x66;
#elif VALIDATION_RUN
volatile ee_s32 seed1_volatile = 0x3415;
volatile ee_s32 seed2_volatile = 0x3415;
volatile ee_s32 seed3_volatile = 0x66;
#else
#error "Select exactly one prescribed performance or validation run"
#endif
#if PERFORMANCE_RUN && VALIDATION_RUN
#error "Conflicting prescribed seed sets"
#endif
volatile ee_s32 seed4_volatile = ITERATIONS;
volatile ee_s32 seed5_volatile = 0;
ee_u32 default_num_contexts = 1;

/* hi/lo/hi retries if the RV32 low word rolls between CSR reads. */
static uint64_t cycle64(void)
{
    uint32_t hi, lo, retry;
    do {
        __asm__ volatile("csrr %0, mcycleh" : "=r"(hi) :: "memory");
        __asm__ volatile("csrr %0, mcycle" : "=r"(lo) :: "memory");
        __asm__ volatile("csrr %0, mcycleh" : "=r"(retry) :: "memory");
    } while (hi != retry);
    return ((uint64_t)hi << 32) | lo;
}

static uint64_t retired64(void)
{
    uint32_t hi, lo, retry;
    do {
        __asm__ volatile("csrr %0, minstreth" : "=r"(hi) :: "memory");
        __asm__ volatile("csrr %0, minstret" : "=r"(lo) :: "memory");
        __asm__ volatile("csrr %0, minstreth" : "=r"(retry) :: "memory");
    } while (hi != retry);
    return ((uint64_t)hi << 32) | lo;
}

static uint64_t cycle_begin, cycle_end, retired_begin, retired_end;
void start_time(void)
{
    retired_begin = retired64();
    cycle_begin = cycle64();
    cache_trace(1u);
}
void stop_time(void)
{
    cycle_end = cycle64();
    retired_end = retired64();
    cache_trace(2u);
}
CORE_TICKS get_time(void) { return cycle_end - cycle_begin; }
secs_ret time_in_secs(CORE_TICKS ticks)
{
    return (double)ticks / (double)170000000;
}

void portable_init(core_portable *p, int *argc, char *argv[])
{
    (void)argc;
    (void)argv;
    _Static_assert(sizeof(ee_ptr_int) == sizeof(void *), "pointer type width");
    _Static_assert(sizeof(ee_u32) == 4, "32-bit benchmark word");
    _Static_assert(sizeof(CORE_TICKS) == 8, "wide benchmark timer");
    console_puts("CM_BEGIN iterations="); console_puthex32(ITERATIONS);
#if PERFORMANCE_RUN
    console_puts(" mode=performance");
#else
    console_puts(" mode=validation");
#endif
    console_puts(" nominal_cpu_hz=0a21fe80\r\n");
    p->portable_id = 1;
}

static void hex64(uint64_t v)
{
    console_puthex32((uint32_t)(v >> 32));
    console_puthex32((uint32_t)v);
}
void portable_fini(core_portable *p)
{
    /* Canonical main's Total ticks casts to RV32 unsigned long. Preserve the
       full value here without modifying any canonical benchmark source. */
    console_puts("CM_COUNTERS cycles="); hex64(get_time());
    console_puts(" retired_bracket="); hex64(retired_end - retired_begin);
    console_puts(" cycle_begin="); hex64(cycle_begin);
    console_puts(" cycle_end="); hex64(cycle_end);
    console_puts(" retired_begin="); hex64(retired_begin);
    console_puts(" retired_end="); hex64(retired_end);
    console_puts("\r\nCM_DONE\r\n");
    /* Separate CSR reads give a wider retired bracket, not an IPC window.
       Exact same-window retired/events must come from the RTL observer. */
    p->portable_id = 0;
}
