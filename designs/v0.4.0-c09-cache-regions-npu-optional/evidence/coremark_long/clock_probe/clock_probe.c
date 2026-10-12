#include <stdint.h>
#include "console.h"
#include "soc.h"

static uint64_t cycle64(void)
{
    uint32_t hi, lo, retry;
    do {
        __asm__ volatile("csrr %0, mcycleh" : "=r"(hi) :: "memory");
        __asm__ volatile("csrr %0, mcycle" : "=r"(lo) :: "memory");
        __asm__ volatile("csrr %0, mcycleh" : "=r"(retry) :: "memory");
    } while (hi != retry);
    return ((uint64_t)hi << 32) | lo;
}

int main(void)
{
    uint32_t sequence = 0;
    console_puts("CLK_PROBE_READY\r\n");
    for (;;) {
        while (!(SOC_UART_STATUS & SOC_UART_STATUS_RX_FULL)) {}
        uint32_t command = SOC_UART_RXDATA;
        if ((uint8_t)command == 'S') {
            uint64_t tick = cycle64();
            console_puts("CLK_SAMPLE sequence=");
            console_puthex32(++sequence);
            console_puts(" cycles=");
            console_puthex32((uint32_t)(tick >> 32));
            console_puthex32((uint32_t)tick);
            console_puts("\r\n");
        }
    }
}
