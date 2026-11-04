#ifndef R15_NPU_METRICS_H
#define R15_NPU_METRICS_H
#include <stdint.h>
#define R15_CPU_HZ 125000000u
#define R15_NPU_HZ 100000000u
typedef struct {
    uint64_t sum_cpu_cycles, window_start;
    uint32_t samples, last_us, min_us, max_us, average_us, fps_milli;
} npu_metrics_t;
static inline uint32_t npu_elapsed_us(uint64_t cycles)
{
    return (uint32_t)(cycles/(R15_CPU_HZ/1000000u));
}
static inline void npu_metrics_reset(npu_metrics_t *m, uint64_t start)
{
    *m=(npu_metrics_t){0}; m->window_start=start; m->min_us=UINT32_MAX;
}
static inline void npu_metrics_add(npu_metrics_t *m,uint64_t begin,uint64_t end)
{
    uint32_t us=npu_elapsed_us(end-begin);
    ++m->samples; m->sum_cpu_cycles+=end-begin; m->last_us=us;
    if (us<m->min_us) m->min_us=us;
    if (us>m->max_us) m->max_us=us;
    m->average_us=npu_elapsed_us(m->sum_cpu_cycles/m->samples);
    if (end>m->window_start)
        m->fps_milli=(uint32_t)((uint64_t)m->samples*R15_CPU_HZ*1000u/(end-m->window_start));
}
#endif
