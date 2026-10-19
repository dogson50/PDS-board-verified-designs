#ifndef XINGSHU_SOC_TIMER_H
#define XINGSHU_SOC_TIMER_H
#include <stdint.h>
#define SOC_TIMER_TIME_LO (*(volatile uint32_t *)UINT32_C(0x10007000))
#define SOC_TIMER_TIME_HI (*(volatile uint32_t *)UINT32_C(0x10007004))
#define SOC_TIMER_CMP_LO  (*(volatile uint32_t *)UINT32_C(0x10007008))
#define SOC_TIMER_CMP_HI  (*(volatile uint32_t *)UINT32_C(0x1000700c))
static inline uint64_t soc_timer_read(void)
{
    uint32_t hi,lo,again;
    do { hi=SOC_TIMER_TIME_HI; lo=SOC_TIMER_TIME_LO; again=SOC_TIMER_TIME_HI; } while(hi!=again);
    return ((uint64_t)hi<<32)|lo;
}
static inline void soc_timer_compare(uint64_t value)
{
    SOC_TIMER_CMP_LO=UINT32_MAX;
    SOC_TIMER_CMP_HI=(uint32_t)(value>>32);
    SOC_TIMER_CMP_LO=(uint32_t)value;
    __asm__ volatile("fence iorw,iorw" ::: "memory");
}
#endif
