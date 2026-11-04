#include <assert.h>
#include <stdio.h>
#include "npu_metrics.h"
int main(void)
{
    npu_metrics_t m;
    uint64_t begin=0xfffffff0ull;
    npu_metrics_reset(&m,begin);
    npu_metrics_add(&m,begin,begin+7500000ull);
    assert(m.samples==1 && m.last_us==60000 && m.min_us==60000 && m.max_us==60000);
    assert(m.average_us==60000 && m.fps_milli==16666);
    npu_metrics_add(&m,begin+8750000ull,begin+16250000ull);
    assert(m.samples==2 && m.last_us==60000 && m.average_us==60000);
    /* 10ms inter-frame delay stays in measured sustained throughput. */
    assert(m.fps_milli==15384);
    npu_metrics_add(&m,begin+20000000ull,begin+30000000ull);
    assert(m.last_us==80000 && m.min_us==60000 && m.max_us==80000 && m.average_us==66666);
    npu_metrics_reset(&m,0x100000000ull*100);
    assert(!m.samples && !m.fps_milli && m.min_us==UINT32_MAX);
    npu_metrics_add(&m,m.window_start,m.window_start+(uint64_t)R15_CPU_HZ*120u);
    assert(m.last_us==120000000u && m.fps_milli==8u);
    puts("PASS actual_C_metrics 64bit_wrap latency sustained_FPS scheduler_gap reset long_window");
    return 0;
}
