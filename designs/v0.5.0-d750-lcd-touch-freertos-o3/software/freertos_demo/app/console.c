#include "console.h"
#include "FreeRTOS.h"
#include "task.h"

#include "soc.h"

void console_putc(char value)
{
    while ((SOC_UART_STATUS & SOC_UART_STATUS_TX_READY) == 0u) {
        /* The UART TX FIFO is one byte; wait for space. */
    }
    SOC_UART_TXDATA = (uint32_t)(uint8_t)value;
}

void console_puts(const char *text)
{
    while (*text != '\0') {
        console_putc(*text++);
    }
}

void console_puthex32(uint32_t value)
{
    static const char digits[] = "0123456789abcdef";
    unsigned int shift;

    for (shift = 28u; ; shift -= 4u) {
        console_putc(digits[(value >> shift) & 0xfu]);
        if (shift == 0u) {
            break;
        }
    }
}

void console_delay(void)
{
    /* Deliberately conservative busy-wait for first board bring-up. */
    volatile uint32_t count;
    for (count = 0u; count < 1250000u; ++count) {
        __asm__ volatile ("nop");
    }
}

void console_lock(void)
{
    taskENTER_CRITICAL();
}

void console_unlock(void)
{
    taskEXIT_CRITICAL();
}
