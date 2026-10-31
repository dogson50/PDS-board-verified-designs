#include <stdint.h>
#include "FreeRTOS.h"
#include "task.h"

static StaticTask_t idle_tcb, camera_tcb;
static StackType_t idle_stack[256] __attribute__((aligned(16)));
static StackType_t camera_stack[512] __attribute__((aligned(16)));
static volatile unsigned timer_interrupts;
extern uint64_t ullNextTime;
extern void camera_cpu_main(void);
extern void freertos_risc_v_trap_handler(void);

static void marker(uint32_t value)
{
    *(volatile uint32_t *)0x100030f0u = value;
}

static uint64_t time_now(void)
{
    volatile uint32_t *timer = (volatile uint32_t *)0x10007000u;
    uint32_t high, low, again;
    do {
        high = timer[1]; low = timer[0]; again = timer[1];
    } while (high != again);
    return ((uint64_t)high << 32) | low;
}

static void compare(uint64_t deadline)
{
    volatile uint32_t *timer = (volatile uint32_t *)0x10007000u;
    timer[2] = UINT32_MAX;
    timer[3] = (uint32_t)(deadline >> 32);
    timer[2] = (uint32_t)deadline;
}

void vPortSetupTimerInterrupt(void)
{
    ullNextTime = time_now() + configMTIME_TICK_INCREMENT;
    compare(ullNextTime);
}

void vPortReloadTimer(void)
{
    ullNextTime += configMTIME_TICK_INCREMENT;
    compare(ullNextTime);
    marker(0xca300000u + ++timer_interrupts);
}

void vApplicationGetIdleTaskMemory(StaticTask_t **tcb, StackType_t **stack,
                                 uint32_t *count)
{
    *tcb = &idle_tcb; *stack = idle_stack; *count = 256u;
}

void __attribute__((noreturn)) freertos_risc_v_application_exception_handler(void)
{
    marker(0xbad0ca20u);
    for (;;) {}
}

void __attribute__((noreturn)) freertos_risc_v_application_interrupt_handler(void)
{
    marker(0xbad0ca21u);
    for (;;) {}
}

static void camera_task(void *argument)
{
    (void)argument;
    marker(0xca200001u);
    vTaskDelay(2);
    TickType_t before = xTaskGetTickCount();
    camera_cpu_main();
    vTaskDelay(2);
    if (xTaskGetTickCount() < before + 2u || timer_interrupts < 4u) {
        marker(0xbad0ca22u);
        for (;;) {}
    }
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    marker(0xca200002u);
    for (;;) vTaskDelay(10);
}

int main(void)
{
    __asm__ volatile("csrw mtvec,%0" :: "r"(freertos_risc_v_trap_handler) : "memory");
    if (!xTaskCreateStatic(camera_task, "camera", 512u, 0, 2u,
                           camera_stack, &camera_tcb)) {
        marker(0xbad0ca23u);
        for (;;) {}
    }
    vTaskStartScheduler();
    marker(0xbad0ca24u);
    for (;;) {}
}
