#ifndef FREERTOS_GT911_H
#define FREERTOS_GT911_H
#include <stdint.h>

extern volatile uint32_t gt911_irq_count;
extern volatile uint32_t gt911_irq_timeouts;
extern volatile uint32_t gt911_irq_faults;
extern volatile uint32_t gt911_ready;
extern volatile uint32_t gt911_io_errors;
/* One shared panel reset BEFORE LCD initialization; caller is LCD task. */
void gt911_prepare(void);

void gt911_task(void *argument);

#endif
