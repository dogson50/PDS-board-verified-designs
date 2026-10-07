#include <stdint.h>

#include "soc.h"

static volatile uint32_t heartbeat_counter;

static void uart_putc(char value)
{
    while ((SOC_UART_STATUS & SOC_UART_STATUS_TX_READY) == 0u) {
        /* The UART TX FIFO is one byte; poll until it can accept a byte. */
    }
    SOC_UART_TXDATA = (uint32_t)(uint8_t)value;
}

static void uart_puts(const char *text)
{
    while (*text != '\0') {
        uart_putc(*text++);
    }
}

static void uart_puthex32(uint32_t value)
{
    static const char digits[] = "0123456789abcdef";
    unsigned int shift;
    for (shift = 28u; ; shift -= 4u) {
        uart_putc(digits[(value >> shift) & 0xfu]);
        if (shift == 0u) {
            break;
        }
    }
}

static void delay(void)
{
    /* Deliberately conservative busy-wait for the first board bring-up. */
    volatile uint32_t count;
    for (count = 0u; count < 1250000u; ++count) {
        __asm__ volatile ("nop");
    }
}

int main(void)
{
    uart_puts("\r\nSoC demo started\r\n");
    uart_puts("reset_vector=0x");
    uart_puthex32(SOC_RESET_VECTOR);
    uart_puts("\r\nCPU=RV32IM I-cache+D-cache\r\n");

    for (;;) {
        uart_puts("heartbeat=0x");
        uart_puthex32(++heartbeat_counter);
        uart_puts("\r\n");
        delay();
    }
}
