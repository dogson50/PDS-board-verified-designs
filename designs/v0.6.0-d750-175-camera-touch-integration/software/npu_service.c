#include "FreeRTOS.h"
#include "task.h"
#include "console.h"
#include "soc.h"
#include "npu_service.h"

#define NPU_REG(offset) (*(volatile uint32_t *)(UINT32_C(0x10003000) + (offset)))
/* Shared uncached DDR, reused only after standalone stress has finished. */
#define INPUT ((volatile uint32_t *)UINT32_C(0x90030000))
#define OUTPUT ((volatile uint32_t *)UINT32_C(0x90031000))
volatile uint32_t soc_npu_irq_count;
volatile uint32_t soc_npu_golden_count;
volatile uint32_t soc_npu_fault;
static volatile uint32_t native_ready, native_result;
static volatile uint32_t last_raw_completion, last_summary;

void soc_npu_interrupt(void)
{
    uint32_t status = NPU_REG(0x200);
    last_summary = NPU_REG(0x004);
    last_raw_completion = NPU_REG(0x120); /* Read pops a valid raw completion. */
    if (status & 2u) {
        native_result = status;
        native_ready = 1u;
        NPU_REG(0x200) = 2u;
    }
    if (NPU_REG(0x400) & 2u) NPU_REG(0x400) = 2u;
    if (NPU_REG(0x600) & 2u) NPU_REG(0x600) = 2u;
    if (last_summary & 2u) NPU_REG(0x008) = 1u;
    /* Drain the peripheral level before claiming/clearing the aggregate IRQ. */
    for (unsigned retry = 0; retry < 64u; ++retry) {
        __asm__ volatile("fence iorw, iorw" ::: "memory");
        if (!(NPU_REG(0x004) & 0x100u)) break;
        if (retry == 63u) soc_npu_fault = 0x100u;
    }
    ++soc_npu_irq_count;
    SOC_IRQ_CLEAR = SOC_IRQ_NPU;
    __asm__ volatile("fence iorw, iorw" ::: "memory");
    SOC_IRQ_EOI = 1u;
}

void soc_npu_init(void)
{
    if (NPU_REG(0) != UINT32_C(0x4e505532)) {
        soc_npu_fault = 1u;
        return;
    }
    if ((SOC_IRQ_PENDING & SOC_IRQ_NPU) || (NPU_REG(0x004) & 0x100u))
        soc_npu_interrupt();
    NPU_REG(0x304) = 1u; /* Clears LUT/coefficient validity, not an enable bit. */
    for (unsigned value = 0; value < 256u; ++value)
        NPU_REG(0x300) = (value << 8) | value;
    for (unsigned channel = 0; channel < 16u; ++channel) {
        NPU_REG(0x310) = channel;
        NPU_REG(0x314) = channel + 1u;
        NPU_REG(0x318) = ((uint32_t)(uint8_t)((int)channel - 4) << 5)
                         | (channel % 3u + 1u);
    }
    if (NPU_REG(0x220) != 0x1ffffu) {
        soc_npu_fault = 4u;
        console_puts("SOC_NPU_CONFIG_FAIL\r\n");
    } else console_puts("SOC_NPU_CONFIG_READY\r\n");
}

static uint8_t golden(unsigned index)
{
    unsigned channel = index % 16u;
    int input = (int)(uint8_t)(129u + index * 37u);
    if (input >= 128) input -= 256;
    int product = input * (int)(channel + 1u);
    int divisor = 1 << (channel % 3u + 1u);
    int scaled = product >= 0 ? product / divisor : -((-product + divisor - 1) / divisor);
    scaled += (int)channel - 4;
    if (scaled > 127) scaled = 127;
    if (scaled < -128) scaled = -128;
    return (uint8_t)scaled;
}

void soc_npu_task(void *argument)
{
    (void)argument;
    vTaskDelay(pdMS_TO_TICKS(1000u));
    for (;;) {
        uint32_t before = soc_npu_irq_count;
        if (!soc_npu_fault) {
            for (unsigned word = 0; word < 16u; ++word) {
                uint32_t packed = 0;
                for (unsigned byte = 0; byte < 4u; ++byte)
                    packed |= (uint32_t)(uint8_t)(129u + (word * 4u + byte) * 37u) << (byte * 8u);
                INPUT[word] = packed;
                OUTPUT[word] = UINT32_C(0x55555555);
            }
            taskENTER_CRITICAL();
            native_ready = 0u;
            NPU_REG(0x204) = 0x30000u;
            NPU_REG(0x208) = 0x31000u;
            NPU_REG(0x20c) = 64u;
            NPU_REG(0x214) = 16u;
            NPU_REG(0x218) = 2u;
            __asm__ volatile("fence iorw, iorw" ::: "memory");
            NPU_REG(0x200) = 1u;
            taskEXIT_CRITICAL();
            TickType_t start = xTaskGetTickCount();
            while (!native_ready && (xTaskGetTickCount() - start) < pdMS_TO_TICKS(1000u))
                vTaskDelay(pdMS_TO_TICKS(1u));
            if (!native_ready || soc_npu_irq_count == before) soc_npu_fault = 2u;
            else if (native_result & 0x1cu) soc_npu_fault = 3u;
            else for (unsigned word = 0; word < 16u; ++word) {
                uint32_t expected = 0;
                for (unsigned byte = 0; byte < 4u; ++byte)
                    expected |= (uint32_t)golden(word * 4u + byte) << (byte * 8u);
                if (OUTPUT[word] != expected) soc_npu_fault = 0x200u + word;
            }
        }
        console_lock();
        if (soc_npu_fault) {
            console_puts("SOC_NPU_FAIL code="); console_puthex32(soc_npu_fault);
            console_puts(" summary="); console_puthex32(last_summary);
            console_puts(" native="); console_puthex32(native_result);
        } else {
            ++soc_npu_golden_count;
            console_puts("SOC_NPU_RTOS_GOLDEN_PASS jobs="); console_puthex32(soc_npu_golden_count);
            console_puts(" irq_count="); console_puthex32(soc_npu_irq_count);
            console_puts(" bytes=00000040");
        }
        console_puts("\r\n"); console_unlock();
        vTaskDelay(pdMS_TO_TICKS(2000u));
    }
}
