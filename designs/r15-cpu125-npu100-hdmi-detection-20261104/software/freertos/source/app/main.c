#include <stdint.h>

#include "FreeRTOS.h"
#include "task.h"
#include "console.h"
#include "gt911.h"
#include "lcd_service.h"
#include "storage_service.h"
#include "benchmark_service.h"
#include "soc_timer.h"
#include "npu_service.h"

#define SOC_LED_VALUE    (*(volatile uint32_t *)(0x10002000u))
#define SOC_LED_OVERRIDE (*(volatile uint32_t *)(0x10002004u))

static StaticTask_t heartbeat_tcb;
static StaticTask_t status_tcb;
static StaticTask_t idle_tcb;
static StaticTask_t touch_tcb;
static StaticTask_t lcd_tcb;
static StaticTask_t storage_tcb;
static StaticTask_t benchmark_tcb;
static StaticTask_t npu_tcb;
static StaticTask_t labels_tcb;
/* The D750 private window supports byte stores through L1/L2. Keep stacks
 * separate from GUI and DMA buffers. The application/ISR stack is also in
 * private DDR; only the UART transfer loader uses a Boot SRAM stack. */
#define DDR_STACK __attribute__((section(".ddr_bss"),aligned(16)))
static StackType_t heartbeat_stack[384] DDR_STACK;
static StackType_t status_stack[384] DDR_STACK;
static StackType_t idle_stack[256] DDR_STACK;
static StackType_t touch_stack[512] DDR_STACK;
static StackType_t lcd_stack[512] DDR_STACK;
static StackType_t storage_stack[1024] DDR_STACK;
static StackType_t benchmark_stack[2048] DDR_STACK;
static StackType_t npu_stack[1024] DDR_STACK;
static StackType_t labels_stack[512] DDR_STACK;

/* The default port handler silently loops. Keep machine exceptions visible
 * over UART even if the fault happened inside a GUI or storage operation. */
__attribute__((used, externally_visible, noreturn))
void freertos_risc_v_application_exception_handler(void)
{
    uint32_t cause,pc,status,value;
    __asm__ volatile ("csrr %0, mcause" : "=r"(cause));
    __asm__ volatile ("csrr %0, mepc" : "=r"(pc));
    __asm__ volatile ("csrr %0, mstatus" : "=r"(status));
    __asm__ volatile ("csrr %0, mtval" : "=r"(value));
    console_puts("FREERTOS_EXCEPTION cause="); console_puthex32(cause);
    console_puts(" pc="); console_puthex32(pc);
    console_puts(" status="); console_puthex32(status); console_puts("\r\n");
    console_puts("FREERTOS_EXCEPTION mtval="); console_puthex32(value); console_puts("\r\n");
    for (;;) { __asm__ volatile ("nop"); }
}

static void set_trap_vector(void)
{
    extern void freertos_risc_v_trap_handler(void);
    uintptr_t vector = (uintptr_t)&freertos_risc_v_trap_handler;
    __asm__ volatile ("csrw mtvec, %0" : : "r"(vector) : "memory");
}

/* Absolute deadlines preserve RTOS ticks across a delayed interrupt.
 * The RV32 compare sequence prevents transient deadlines in the past. */
extern uint64_t ullNextTime;
void vPortSetupTimerInterrupt(void)
{
    ullNextTime=soc_timer_read()+(uint32_t)configMTIME_TICK_INCREMENT;
    soc_timer_compare(ullNextTime);
}
__attribute__((used,externally_visible))
void vPortReloadTimer(void)
{
    ullNextTime+=(uint32_t)configMTIME_TICK_INCREMENT;
    soc_timer_compare(ullNextTime);
}

static void heartbeat_task(void *argument)
{
    (void)argument;
    for (;;) {
        SOC_LED_VALUE = 0x01u;
        console_lock();
        console_puts("FREERTOS_HEARTBEAT\r\n");
        console_unlock();
        vTaskDelay(pdMS_TO_TICKS(500));
    }
}

static void status_task(void *argument)
{
    (void)argument;
    for (;;) {
        SOC_LED_VALUE = 0x02u;
        console_lock();
        console_puts("FREERTOS_STATUS tick=");
        console_puthex32((uint32_t)xTaskGetTickCount());
        console_puts(" touch_irq=");
        console_puthex32(gt911_irq_count);
        console_puts(" irq_faults=");
        console_puthex32(gt911_irq_faults);
        console_puts("\r\n");
        console_unlock();
        vTaskDelay(pdMS_TO_TICKS(1000));
    }
}

void vApplicationGetIdleTaskMemory( StaticTask_t **tcb,
                                    StackType_t **stack,
                                    uint32_t *stack_size )
{
    *tcb = &idle_tcb;
    *stack = idle_stack;
    *stack_size = (uint32_t)(sizeof(idle_stack) / sizeof(idle_stack[0]));
}

int main(void)
{
    TaskHandle_t heartbeat_handle;
    TaskHandle_t status_handle;
    TaskHandle_t touch_handle;
    TaskHandle_t lcd_handle;
    TaskHandle_t storage_handle;
    TaskHandle_t benchmark_handle;
    TaskHandle_t npu_handle;
    TaskHandle_t labels_handle;

    SOC_LED_OVERRIDE = 1u;
    SOC_LED_VALUE = 0x03u;
    console_puts("FREERTOS_BOOT R15 CPU125 NPU100 SD_DMA RGB565 COCO80\r\n");
    set_trap_vector();

    heartbeat_handle = xTaskCreateStatic(heartbeat_task, "heartbeat",
                                         sizeof(heartbeat_stack) / sizeof(heartbeat_stack[0]),
                                         NULL, 2, heartbeat_stack, &heartbeat_tcb);
    status_handle = xTaskCreateStatic(status_task, "status",
                                      sizeof(status_stack) / sizeof(status_stack[0]),
                                      NULL, 1, status_stack, &status_tcb);
    touch_handle = xTaskCreateStatic(gt911_task, "gt911",
                                     sizeof(touch_stack) / sizeof(touch_stack[0]),
                                     NULL, 1, touch_stack, &touch_tcb);
    lcd_handle = xTaskCreateStatic(lcd_service_task, "lcd",
                                   sizeof(lcd_stack) / sizeof(lcd_stack[0]),
                                   NULL, 2, lcd_stack, &lcd_tcb);
    storage_handle = xTaskCreateStatic(storage_service_task, "storage",
                                       sizeof(storage_stack) / sizeof(storage_stack[0]),
                                       NULL, 1, storage_stack, &storage_tcb);
    benchmark_handle = xTaskCreateStatic(benchmark_service_task, "coremark",
                                         sizeof(benchmark_stack)/sizeof(benchmark_stack[0]),
                                         NULL, 1, benchmark_stack, &benchmark_tcb);
    npu_handle = xTaskCreateStatic(npu_service_task, "npu",
                                    sizeof(npu_stack)/sizeof(npu_stack[0]),
                                    NULL, 3, npu_stack, &npu_tcb);
    labels_handle = xTaskCreateStatic(npu_labels_task, "labels",
                                      sizeof(labels_stack)/sizeof(labels_stack[0]),
                                      NULL, 1, labels_stack, &labels_tcb);
    configASSERT(heartbeat_handle != NULL);
    configASSERT(status_handle != NULL);
    configASSERT(touch_handle != NULL);
    configASSERT(lcd_handle != NULL);
    configASSERT(storage_handle != NULL);
    configASSERT(benchmark_handle != NULL);
    configASSERT(npu_handle != NULL);
    configASSERT(labels_handle != NULL);

    console_puts("FREERTOS_SCHEDULER_START\r\n");
    vTaskStartScheduler();
    for (;;) {
    }
}
