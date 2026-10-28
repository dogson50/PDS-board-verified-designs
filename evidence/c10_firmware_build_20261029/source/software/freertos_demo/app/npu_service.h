#ifndef SOC_V06_NPU_SERVICE_H
#define SOC_V06_NPU_SERVICE_H
#include <stdint.h>
extern volatile uint32_t soc_npu_irq_count;
extern volatile uint32_t soc_npu_golden_count;
extern volatile uint32_t soc_npu_fault;
void soc_npu_init(void);
void soc_npu_interrupt(void);
void soc_npu_task(void *argument);
#endif
