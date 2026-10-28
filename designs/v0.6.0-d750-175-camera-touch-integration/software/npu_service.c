#include "FreeRTOS.h"
#include "task.h"
#include "console.h"
#include "soc.h"
#include "npu_service.h"

#define NPU_REG(offset) (*(volatile uint32_t *)(UINT32_C(0x10003000) + (offset)))
#define C10_ID UINT32_C(0x50313700)
#define C10_STATUS_OP0 (1u << 1)
#define C10_STATUS_ERROR (1u << 3)
#define C10_STATUS_SUBMIT_READY (1u << 6)

/* The optimized C10 endpoint is not PF26-compatible.  Keep this first
 * service to the documented one-shot handshake until graph74 firmware and
 * its DDR Golden buffers are integrated and tested on the board. */
volatile uint32_t soc_npu_irq_count;
volatile uint32_t soc_npu_golden_count;
volatile uint32_t soc_npu_fault;
static volatile uint32_t last_status;

void soc_npu_interrupt(void)
{
    last_status = NPU_REG(0x004);
    ++soc_npu_irq_count;
    SOC_IRQ_CLEAR = SOC_IRQ_NPU;
    __asm__ volatile("fence iorw, iorw" ::: "memory");
    SOC_IRQ_EOI = 1u;
}

void soc_npu_init(void)
{
    if (NPU_REG(0x000) != C10_ID) {
        soc_npu_fault = 1u;
        console_puts("SOC_NPU_C10_ID_FAIL\r\n");
    } else {
        console_puts("SOC_NPU_C10_CONFIG_READY\r\n");
    }
}

void soc_npu_task(void *argument)
{
    (void)argument;
    vTaskDelay(pdMS_TO_TICKS(1000u));
    if (soc_npu_fault) {
        console_puts("SOC_NPU_C10_FAIL code=00000001\r\n");
        vTaskDelete(NULL);
    }
    NPU_REG(0x008) = 1u;
    for (uint32_t timeout = 0; timeout < 5000000u; ++timeout) {
        uint32_t status = NPU_REG(0x004);
        last_status = status;
        if (status & C10_STATUS_ERROR) {
            soc_npu_fault = 2u;
            break;
        }
        if ((status & C10_STATUS_OP0) && (status & C10_STATUS_SUBMIT_READY)) {
            NPU_REG(0x008) = 2u;
            console_puts("SOC_NPU_C10_OP0_READY pending_graph74_golden\r\n");
            break;
        }
    }
    if (!last_status || (last_status & C10_STATUS_ERROR)) soc_npu_fault = 3u;
    console_lock();
    if (soc_npu_fault) {
        console_puts("SOC_NPU_C10_FAIL code=");
        console_puthex32(soc_npu_fault);
    } else {
        console_puts("SOC_NPU_C10_HANDSHAKE_PASS golden_pending jobs=");
        console_puthex32(soc_npu_golden_count);
        console_puts(" status=");
        console_puthex32(last_status);
    }
    console_puts("\r\n");
    console_unlock();
    vTaskDelete(NULL);
}
