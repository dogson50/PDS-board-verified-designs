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

/* Native SD read controller (AXI2SD) register window. */
#define SOC_SD_BASE_ADDR         UINT32_C(0x10001000)
#define SOC_SD_CTRL              (*(volatile uint32_t *)(SOC_SD_BASE_ADDR + 0x000))
#define SOC_SD_LBA               (*(volatile uint32_t *)(SOC_SD_BASE_ADDR + 0x004))
#define SOC_SD_COUNT             (*(volatile uint32_t *)(SOC_SD_BASE_ADDR + 0x008))
#define SOC_SD_CARD_STAT         (*(volatile uint32_t *)(SOC_SD_BASE_ADDR + 0x00c))
#define SOC_SD_DATA_STAT         (*(volatile uint32_t *)(SOC_SD_BASE_ADDR + 0x010))
#define SOC_SD_CARD_TYPE         (*(volatile uint32_t *)(SOC_SD_BASE_ADDR + 0x014))
#define SOC_SD_FIFO_LEVEL        (*(volatile uint32_t *)(SOC_SD_BASE_ADDR + 0x018))
#define SOC_SD_FIFO_DATA         (*(volatile uint32_t *)(SOC_SD_BASE_ADDR + 0x01c))
#define SOC_SD_STATUS            (*(volatile uint32_t *)(SOC_SD_BASE_ADDR + 0x020))
#define SOC_SD_DMA_DEST          (*(volatile uint32_t *)(SOC_SD_BASE_ADDR + 0x024))
#define SOC_SD_DMA_STATUS        (*(volatile uint32_t *)(SOC_SD_BASE_ADDR + 0x028))
#define SOC_SD_CTRL_START        UINT32_C(1 << 0)
#define SOC_SD_CTRL_CLEAR_FIFO   UINT32_C(1 << 1)
#define SOC_SD_CTRL_CLEAR_STATUS UINT32_C(1 << 2)
#define SOC_SD_CTRL_DMA_START    UINT32_C(1 << 3)
#define SOC_SD_STATUS_WAIT       UINT32_C(1 << 0)
#define SOC_SD_STATUS_BUSY       UINT32_C(1 << 1)
#define SOC_SD_STATUS_DONE       UINT32_C(1 << 2)
#define SOC_SD_STATUS_ERROR      UINT32_C(1 << 3)
#define SOC_SD_STATUS_OVERFLOW   UINT32_C(1 << 4)
#define SOC_SD_DMA_STATUS_MODE   UINT32_C(1 << 0)
#define SOC_SD_DMA_STATUS_BUSY   UINT32_C(1 << 1)
#define SOC_SD_DMA_STATUS_DONE   UINT32_C(1 << 2)
#define SOC_SD_DMA_STATUS_ERROR  UINT32_C(1 << 3)

/* LED peripheral: value is visible after override is enabled. */
#define SOC_LED_BASE_ADDR        UINT32_C(0x10002000)
#define SOC_LED_VALUE            (*(volatile uint32_t *)(SOC_LED_BASE_ADDR + 0x000))
#define SOC_LED_OVERRIDE         (*(volatile uint32_t *)(SOC_LED_BASE_ADDR + 0x004))

/* Aggregated external IRQ controller. A clear write also claims the source;
 * EOI returns from one nested service level. */
#define SOC_IRQ_BASE_ADDR        UINT32_C(0x10005000)
#define SOC_IRQ_PENDING          (*(volatile uint32_t *)(SOC_IRQ_BASE_ADDR + 0x000))
#define SOC_IRQ_CLEAR            (*(volatile uint32_t *)(SOC_IRQ_BASE_ADDR + 0x000))
#define SOC_IRQ_EOI              (*(volatile uint32_t *)(SOC_IRQ_BASE_ADDR + 0x004))
#define SOC_IRQ_UART_RX          UINT32_C(1 << 0)
#define SOC_IRQ_NPU              UINT32_C(1 << 1)
#define SOC_IRQ_TOUCH            UINT32_C(1 << 2)
/* LCD+0x34: bit0 enable, bits2:1 GT911 Module_Switch1 trigger mode.
 * LCD+0x38: bit0 synchronized INT, bit1 input armed after reset/drive. */
#define SOC_TOUCH_IRQ_CTRL       (*(volatile uint32_t *)(UINT32_C(0x10006034)))
#define SOC_TOUCH_IRQ_STATUS     (*(volatile uint32_t *)(UINT32_C(0x10006038)))

#define SOC_BOOT_BASE_ADDR   UINT32_C(0x00000000)
#define SOC_BOOT_LIMIT_ADDR  UINT32_C(0x00010000)
#define SOC_RESET_VECTOR      UINT32_C(0x00002000)

/* The SD->DDR W2 engine bypasses the CPU D-cache.  Use the uncached shared
 * window for buffers that the CPU will inspect after a DMA completes. */
#define SOC_CPU_SHARED_BASE_ADDR  UINT32_C(0x90000000)
#define SOC_CPU_SHARED_LIMIT_ADDR UINT32_C(0x9fffffff)

#endif
