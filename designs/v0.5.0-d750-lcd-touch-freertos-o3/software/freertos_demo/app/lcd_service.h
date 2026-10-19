#ifndef FREERTOS_LCD_SERVICE_H
#define FREERTOS_LCD_SERVICE_H

#include "FreeRTOS.h"
#include "task.h"

void lcd_service_task(void *argument);
BaseType_t lcd_service_is_ready(void);
void lcd_service_flush(const uint16_t *pixels, uint16_t x0, uint16_t y0,
                       uint16_t x1, uint16_t y1);

#endif
