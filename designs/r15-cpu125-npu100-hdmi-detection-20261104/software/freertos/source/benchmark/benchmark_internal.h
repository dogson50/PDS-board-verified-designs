#ifndef XINGSHU_BENCHMARK_INTERNAL_H
#define XINGSHU_BENCHMARK_INTERNAL_H
#include <stdarg.h>
#include "benchmark_service.h"
void benchmark_observe(const char *format, va_list arguments);
void benchmark_core_run(uint32_t validation, benchmark_run_t *result);
#endif
