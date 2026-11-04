#ifndef XINGSHU_BENCHMARK_SERVICE_H
#define XINGSHU_BENCHMARK_SERVICE_H
#include <stdint.h>
enum { BENCH_IDLE, BENCH_QUEUED, BENCH_PERFORMANCE, BENCH_VALIDATION, BENCH_PASS, BENCH_FAIL };
typedef struct {
    uint64_t cycles;
    uint32_t iterations, time_ms, rate_milli, per_mhz_milli, crc_ok, time_retries;
    uint32_t timed_windows, irq_enabled_ok, timed_ticks;
    uint16_t seed_crc, list_crc, matrix_crc, state_crc, final_crc;
} benchmark_run_t;
typedef struct {
    uint32_t state, sequence, run_id, elapsed_ms;
    benchmark_run_t performance, validation;
} benchmark_status_t;
int benchmark_request_run(void);
void benchmark_snapshot(benchmark_status_t *status);
void benchmark_export_uart(void);
void benchmark_service_task(void *argument);
/* ISR only records commands; the benchmark task performs all work. */
void benchmark_uart_receive(uint8_t value);
#endif
