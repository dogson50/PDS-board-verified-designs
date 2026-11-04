#include "FreeRTOS.h"
TickType_t xTaskGetTickCount(void);
void vTaskDelay(TickType_t ticks);
TaskHandle_t xTaskGetCurrentTaskHandle(void);
uint32_t ulTaskNotifyTake(BaseType_t clear,TickType_t ticks);
void xTaskNotifyGive(TaskHandle_t handle);
void vTaskNotifyGiveFromISR(TaskHandle_t handle,BaseType_t *higher);
uint32_t uxTaskGetStackHighWaterMark(TaskHandle_t handle);
