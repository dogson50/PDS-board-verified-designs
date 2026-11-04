#include "FreeRTOS.h"
#include "task.h"
#include "console.h"
#include "lcd_service.h"
#include "storage_service.h"
#include "benchmark_service.h"
#include "benchmark_internal.h"
#include "npu_service.h"

static benchmark_status_t report;
static TickType_t request_tick;
static volatile uint32_t uart_commands;
static int running(uint32_t state) { return state>=BENCH_QUEUED && state<=BENCH_VALIDATION; }
int benchmark_request_run(void)
{
    uint32_t id,sequence;
    taskENTER_CRITICAL();
    if (running(report.state)) { taskEXIT_CRITICAL(); return 0; }
    id=report.run_id+1u; sequence=report.sequence+1u;
    report=(benchmark_status_t){0}; report.run_id=id; report.sequence=sequence;
    report.state=BENCH_QUEUED; request_tick=xTaskGetTickCount();
    taskEXIT_CRITICAL();
    /* Drain the current NPU frame before entering either timed CPU window. */
    (void)npu_request(0);
    console_lock(); console_puts("CM_OS_QUEUED stopping_npu=1\r\n"); console_unlock();
    return 1;
}
void benchmark_snapshot(benchmark_status_t *status)
{
    taskENTER_CRITICAL(); *status=report;
    if (running(report.state)) status->elapsed_ms=(xTaskGetTickCount()-request_tick)*portTICK_PERIOD_MS;
    taskEXIT_CRITICAL();
}
void benchmark_uart_receive(uint8_t value)
{
    if (value=='c' && !running(report.state)) uart_commands|=1u;
    if (value=='r') uart_commands|=2u;
}
static void hex64(uint64_t value)
{
    console_puthex32((uint32_t)(value>>32)); console_puthex32((uint32_t)value);
}
static void export_run(const char *mode,const benchmark_run_t *r)
{
    console_puts("CM_OS_RESULT mode="); console_puts(mode);
    console_puts(" iterations="); console_puthex32(r->iterations);
    console_puts(" cycles="); hex64(r->cycles);
    console_puts(" ms="); console_puthex32(r->time_ms);
    console_puts(" rate_milli="); console_puthex32(r->rate_milli);
    console_puts(" per_mhz_milli="); console_puthex32(r->per_mhz_milli);
    console_puts(" valid="); console_puthex32(r->crc_ok);
    console_puts(" time_retries="); console_puthex32(r->time_retries);
    console_puts(" timed_windows="); console_puthex32(r->timed_windows);
    console_puts(" irq_enabled_ok="); console_puthex32(r->irq_enabled_ok);
    console_puts(" timed_ticks="); console_puthex32(r->timed_ticks);
    console_puts(" seedcrc="); console_puthex32(r->seed_crc);
    console_puts(" list="); console_puthex32(r->list_crc);
    console_puts(" matrix="); console_puthex32(r->matrix_crc);
    console_puts(" state="); console_puthex32(r->state_crc);
    console_puts(" final="); console_puthex32(r->final_crc); console_puts("\r\n");
}
void benchmark_export_uart(void)
{
    benchmark_status_t s; benchmark_snapshot(&s);
    console_lock();
    console_puts("CM_OS_PROFILE r15_lcd_touch cpu_hz="); console_puthex32(configCPU_CLOCK_HZ);
    console_puts(" compiler=GCC15.2.0 flags=O3,inline,unroll,noLTO code=private_cached_DDR data=private_cached_DDR measurement=FreeRTOS_interactive interrupts=enabled touch=enabled navigation=enabled\r\n");
    console_puts("CM_OS_REPORT run="); console_puthex32(s.run_id);
    console_puts(" status="); console_puthex32(s.state);
    console_puts(" elapsed_ms="); console_puthex32(s.elapsed_ms); console_puts("\r\n");
    export_run("performance",&s.performance); export_run("validation",&s.validation);
    console_puts("CM_OS_REPORT_END\r\n"); console_unlock();
}
static void publish(uint32_t state,const benchmark_run_t *result)
{
    taskENTER_CRITICAL();
    if (result) {
        if (report.state==BENCH_PERFORMANCE) report.performance=*result;
        else report.validation=*result;
    }
    report.state=state; ++report.sequence;
    report.elapsed_ms=(xTaskGetTickCount()-request_tick)*portTICK_PERIOD_MS;
    taskEXIT_CRITICAL();
}
static void benchmark_service_step(void)
{
    benchmark_run_t result; uint32_t commands;
        taskENTER_CRITICAL(); commands=uart_commands; uart_commands=0; taskEXIT_CRITICAL();
        if (commands&1u) (void)benchmark_request_run();
        if (commands&2u) benchmark_export_uart();
        if (report.state!=BENCH_QUEUED || !lcd_service_is_ready() || storage_state==STORAGE_LOADING) {
            return;
        }
        if (npu_is_active()) {
            if ((xTaskGetTickCount()-request_tick)*portTICK_PERIOD_MS>=5000u) {
                publish(BENCH_FAIL,0);
                console_lock(); console_puts("CM_OS_NPU_DRAIN_TIMEOUT\r\n"); console_unlock();
                benchmark_export_uart();
            }
            return;
        }
        publish(BENCH_PERFORMANCE,0);
        console_lock(); console_puts("CM_OS_PERFORMANCE_BEGIN calibration=auto\r\n"); console_unlock();
        benchmark_core_run(0,&result);
        if (!result.crc_ok) { publish(BENCH_FAIL,&result); benchmark_export_uart(); return; }
        publish(BENCH_VALIDATION,&result);
        console_lock(); console_puts("CM_OS_VALIDATION_BEGIN calibration=auto\r\n"); console_unlock();
        benchmark_core_run(1,&result);
        publish(result.crc_ok?BENCH_PASS:BENCH_FAIL,&result);
        console_lock(); console_puts(result.crc_ok?"CM_OS_BOTH_PASS\r\n":"CM_OS_FAILED\r\n"); console_unlock();
        benchmark_export_uart();
        console_lock(); console_puts("CM_OS_STACK_FREE_WORDS=");
        console_puthex32((uint32_t)uxTaskGetStackHighWaterMark(NULL)); console_puts("\r\n"); console_unlock();
}
void benchmark_service_task(void *argument)
{
    (void)argument;
    console_lock(); console_puts("CM_OS_SERVICE_READY UART c=run r=report\r\n"); console_unlock();
    for (;;) { benchmark_service_step(); vTaskDelay(pdMS_TO_TICKS(100u)); }
}
