#include "coremark.h"
#include "benchmark_internal.h"
#include "FreeRTOS.h"
#include "task.h"
#include "console.h"

volatile ee_s32 seed1_volatile,seed2_volatile;
volatile ee_s32 seed3_volatile=0x66,seed4_volatile=0,seed5_volatile=0;
ee_u32 default_num_contexts=1;
static uint8_t arena[TOTAL_DATA_SIZE] __attribute__((section(".ddr_bss"),aligned(16)));
static uint64_t begin_cycles,end_cycles;
static uint32_t timed_windows,irq_enabled_ok,timed_ticks;
static TickType_t begin_tick;
static benchmark_run_t observed;
static uint32_t validated,errors,arena_in_use;
extern int xingshu_coremark_main(void);

static uint64_t cycle64(void)
{
    uint32_t hi,lo,again;
    do {
        __asm__ volatile("csrr %0,mcycleh" : "=r"(hi) :: "memory");
        __asm__ volatile("csrr %0,mcycle" : "=r"(lo) :: "memory");
        __asm__ volatile("csrr %0,mcycleh" : "=r"(again) :: "memory");
    } while (hi!=again);
    return ((uint64_t)hi<<32)|lo;
}
void start_time(void)
{
    uint32_t status;
    /* Keep normal RTOS scheduling, touch and page navigation alive. Count
     * every cycle, including preemption and interaction; never mask MIE. */
    __asm__ volatile("csrr %0,mstatus" : "=r"(status) :: "memory");
    if (!(status&8u)) irq_enabled_ok=0;
    ++timed_windows;
    begin_tick=xTaskGetTickCount();
    begin_cycles=cycle64();
}
void stop_time(void)
{
    uint32_t status;
    end_cycles=cycle64();
    timed_ticks+=(uint32_t)(xTaskGetTickCount()-begin_tick);
    __asm__ volatile("csrr %0,mstatus" : "=r"(status) :: "memory");
    if (!(status&8u)) irq_enabled_ok=0;
}
CORE_TICKS get_time(void) { return end_cycles-begin_cycles; }
/* Match the bare-metal port's fractional calibration/reporting. GUI scores
 * continue to use integer arithmetic on the full raw 64-bit cycle count. */
secs_ret time_in_secs(CORE_TICKS ticks) { return (secs_ret)ticks/(secs_ret)configCPU_CLOCK_HZ; }
void portable_init(core_portable *p,int *argc,char *argv[])
{
    (void)argc; (void)argv;
    _Static_assert(sizeof(ee_u32)==4,"CoreMark requires 32-bit words");
    _Static_assert(sizeof(ee_ptr_int)==sizeof(void *),"CoreMark pointer width");
    _Static_assert(sizeof(CORE_TICKS)==8,"64-bit timer required");
    p->portable_id=1;
}
void portable_fini(core_portable *p) { p->portable_id=0; }
void *portable_malloc(ee_size_t size)
{
    configASSERT(size==TOTAL_DATA_SIZE && !arena_in_use);
    arena_in_use=1;
    return arena;
}
void portable_free(void *p) { configASSERT(p==arena && arena_in_use); arena_in_use=0; }
static int prefix(const char *s,const char *p)
{
    while (*p) if (*s++!=*p++) return 0;
    return 1;
}
/* Observe the unmodified upstream reporting path, outside iterate(). The
 * original benchmark still performs all seed and algorithm CRC checks. */
void benchmark_observe(const char *format,va_list arguments)
{
    va_list ap; va_copy(ap,arguments);
    if (prefix(format,"Iterations       :")) observed.iterations=(uint32_t)va_arg(ap,unsigned long);
    else if (prefix(format,"seedcrc")) observed.seed_crc=(uint16_t)va_arg(ap,int);
    else if (prefix(format,"[%d]crc")) {
        (void)va_arg(ap,int);
        if (prefix(format,"[%d]crclist")) observed.list_crc=(uint16_t)va_arg(ap,int);
        else if (prefix(format,"[%d]crcmatrix")) observed.matrix_crc=(uint16_t)va_arg(ap,int);
        else if (prefix(format,"[%d]crcstate")) observed.state_crc=(uint16_t)va_arg(ap,int);
        else if (prefix(format,"[%d]crcfinal")) observed.final_crc=(uint16_t)va_arg(ap,int);
    }
    if (prefix(format,"Correct operation validated.")) validated=1;
    if (prefix(format,"ERROR!") || prefix(format,"[%u]ERROR!") ||
        prefix(format,"Errors detected") || prefix(format,"Cannot validate")) errors=1;
    va_end(ap);
}
static int expected_crc(uint32_t validation)
{
    return observed.seed_crc==(validation?0x18f2u:0xe9f5u) &&
        observed.list_crc==(validation?0xe3c1u:0xe714u) &&
        observed.matrix_crc==(validation?0x0747u:0x1fd7u) &&
        observed.state_crc==(validation?0x8d84u:0x8e3au);
}
void benchmark_core_run(uint32_t validation,benchmark_run_t *result)
{
    uint64_t rate,next_iterations; uint32_t attempt;
    seed1_volatile=seed2_volatile=validation?0x3415:0;
    seed3_volatile=0x66; seed4_volatile=0; seed5_volatile=0;
    timed_windows=0; irq_enabled_ok=1; timed_ticks=0;
    for (attempt=0;attempt<3u;++attempt) {
        observed=(benchmark_run_t){0}; validated=errors=0;
        /* Keep upstream calibration and iteration code intact. A GUI redraw
         * can slow calibration more than the actual run, yielding <10 s.
         * In that case rerun the complete canonical initialization/benchmark
         * with enough iterations for 15 s at the just-observed speed. */
        (void)xingshu_coremark_main(); observed.cycles=get_time();
        if (observed.cycles >= (uint64_t)configCPU_CLOCK_HZ*10u ||
            !observed.cycles || !observed.iterations || !expected_crc(validation) || attempt==2u) break;
        next_iterations=((uint64_t)observed.iterations*configCPU_CLOCK_HZ*15u+observed.cycles-1u)/observed.cycles;
        if (next_iterations>50000000u) break;
        seed4_volatile=(ee_s32)next_iterations;
        console_lock(); console_puts("CM_OS_RETRY_SHORT mode="); console_puts(validation?"validation":"performance");
        console_puts(" previous_ms="); console_puthex32((uint32_t)(observed.cycles/(configCPU_CLOCK_HZ/1000u)));
        console_puts(" next_iterations="); console_puthex32((uint32_t)next_iterations);
        console_puts("\r\n"); console_unlock();
    }
    observed.time_retries=attempt;
    observed.timed_windows=timed_windows;
    observed.irq_enabled_ok=irq_enabled_ok;
    observed.timed_ticks=timed_ticks;
    observed.time_ms=(uint32_t)(observed.cycles/(configCPU_CLOCK_HZ/1000u));
    observed.crc_ok=validated && !errors && observed.iterations && irq_enabled_ok &&
        observed.cycles >= (uint64_t)configCPU_CLOCK_HZ*10u &&
        expected_crc(validation);
    /* Bound the intermediate product. Results are exposed only after both
     * prescribed modes pass; no value from a previous request survives. */
    if (observed.crc_ok && observed.iterations<=50000000u) {
        rate=(uint64_t)observed.iterations*configCPU_CLOCK_HZ*1000u/observed.cycles;
        if (rate<=UINT32_MAX) {
            observed.rate_milli=(uint32_t)rate;
            observed.per_mhz_milli=(uint32_t)(rate/(configCPU_CLOCK_HZ/1000000u));
        } else observed.crc_ok=0;
    } else observed.crc_ok=0;
    *result=observed;
}
