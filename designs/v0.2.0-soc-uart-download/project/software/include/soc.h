#ifndef SOC_DEMO_SOC_H
#define SOC_DEMO_SOC_H

#include <stdint.h>

/* soc_interconnect maps the UART peripheral into the MMIO window. */
#define SOC_UART_BASE_ADDR   UINT32_C(0x10000000)
#define SOC_UART_TXDATA      (*(volatile uint32_t *)(SOC_UART_BASE_ADDR + 0x000))
#define SOC_UART_STATUS      (*(volatile uint32_t *)(SOC_UART_BASE_ADDR + 0x004))
#define SOC_UART_RXDATA      (*(volatile uint32_t *)(SOC_UART_BASE_ADDR + 0x008))

#define SOC_UART_STATUS_TX_READY UINT32_C(1 << 0)
#define SOC_UART_STATUS_RX_FULL  UINT32_C(1 << 1)

#define SOC_BOOT_BASE_ADDR   UINT32_C(0x00000000)
#define SOC_BOOT_LIMIT_ADDR  UINT32_C(0x00010000)
#define SOC_RESET_VECTOR      UINT32_C(0x00002000)

#endif
