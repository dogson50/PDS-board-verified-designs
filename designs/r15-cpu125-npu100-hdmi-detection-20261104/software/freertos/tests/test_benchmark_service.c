#include <assert.h>
#include <stdio.h>
#include <string.h>
#define configCPU_CLOCK_HZ 125000000u
#include "../source/app/benchmark_service.c"

volatile uint32_t storage_state=STORAGE_READY;
static unsigned active,stop_requests,core_calls,failed_mode,lcd_ready=1;
static TickType_t ticks;
static char output[16000];
TickType_t xTaskGetTickCount(void) { return ticks; }
void vTaskDelay(TickType_t delay) { ticks+=delay; }
uint32_t uxTaskGetStackHighWaterMark(TaskHandle_t task) { (void)task; return 512; }
BaseType_t lcd_service_is_ready(void) { return lcd_ready; }
int npu_is_active(void) { return active; }
int npu_request(unsigned mode) { assert(mode==0); ++stop_requests; return 1; }
void console_lock(void) {}
void console_unlock(void) {}
void console_puts(const char *text) {
    assert(strlen(output)+strlen(text)<sizeof(output)); strcat(output,text);
}
void console_puthex32(uint32_t value) { (void)value; }
void benchmark_core_run(uint32_t validation,benchmark_run_t *result)
{
    assert(!active && storage_state!=STORAGE_LOADING && lcd_ready);
    assert(report.state==(validation?BENCH_VALIDATION:BENCH_PERFORMANCE));
    ++core_calls; ticks+=12000;
    *result=(benchmark_run_t){.iterations=10000,.cycles=1500000000u,.time_ms=12000,
        .rate_milli=833333,.per_mhz_milli=6666,.crc_ok=failed_mode!=validation,
        .irq_enabled_ok=1,.timed_ticks=12000};
}
static void reset(void)
{
    report=(benchmark_status_t){0}; request_tick=uart_commands=0;
    ticks=core_calls=stop_requests=active=0; failed_mode=2; lcd_ready=1;
    storage_state=STORAGE_READY; output[0]=0;
}
int main(void)
{
    reset(); active=1;
    assert(benchmark_request_run() && report.state==BENCH_QUEUED && stop_requests==1);
    assert(!benchmark_request_run() && stop_requests==1);
    for(unsigned i=0;i<30;++i) { ++ticks; benchmark_service_step(); assert(!core_calls); }
    active=0; benchmark_service_step();
    assert(report.state==BENCH_PASS && core_calls==2 && report.performance.crc_ok && report.validation.crc_ok);
    assert(strstr(output,"CM_OS_BOTH_PASS") && report.performance.cycles==1500000000u);
    puts("PASS CPU_request_during_NPU_run accepted_once waits_for_safe_idle both_modes_pass");

    reset(); active=1; ticks=UINT32_MAX-1000u;
    assert(benchmark_request_run()); ticks+=5000u; benchmark_service_step();
    assert(report.state==BENCH_FAIL && !core_calls && strstr(output,"CM_OS_NPU_DRAIN_TIMEOUT"));
    assert(!report.performance.crc_ok && !report.validation.crc_ok);
    puts("PASS stuck_NPU_timeout refuses_CPU_measurement timer_wrap no_stale_score");

    for(unsigned mode=0;mode<2;++mode) {
        reset(); failed_mode=mode;
        benchmark_uart_receive('c'); benchmark_service_step();
        assert(report.state==BENCH_FAIL && core_calls==mode+1 && stop_requests==1);
        assert(!report.validation.crc_ok);
    }
    reset(); lcd_ready=0; storage_state=STORAGE_LOADING;
    assert(benchmark_request_run()); benchmark_service_step(); assert(!core_calls);
    lcd_ready=1; benchmark_service_step(); assert(!core_calls);
    storage_state=STORAGE_READY; benchmark_service_step();
    assert(report.state==BENCH_PASS && core_calls==2);
    assert(benchmark_request_run() && !report.performance.crc_ok && !report.validation.crc_ok);
    puts("PASS actual_benchmark_service UART GUI_shared_entry CRC_failure storage_LCD_gates rerun_clears_score");
    return 0;
}
