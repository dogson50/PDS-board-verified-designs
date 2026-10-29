#include <stdint.h>
#include "soc.h"
#include "rearm_config.h"

#define NPU(off) (*(volatile uint32_t *)(UINT32_C(0x10003000) + (off)))

static void stop(uint32_t marker)
{
    SOC_LED_VALUE = marker;
    for (;;) __asm__ volatile("nop");
}

static uint32_t crc_words(uint32_t address, unsigned words)
{
    volatile const uint32_t *source = (volatile const uint32_t *)(uintptr_t)address;
    uint32_t crc = UINT32_C(0xffffffff);
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    for (unsigned i = 0; i < words; ++i) {
        uint32_t word = source[i];
        for (unsigned byte = 0; byte < 4; ++byte) {
            crc ^= word & 255u;
            word >>= 8;
            for (unsigned bit = 0; bit < 8; ++bit)
                crc = (crc >> 1) ^ ((0u - (crc & 1u)) & UINT32_C(0xedb88320));
        }
    }
    return ~crc;
}

static void wait_status(uint32_t mask)
{
    uint32_t begin = NPU(0x00c);
    while ((NPU(4) & mask) != mask) {
        if ((NPU(4) & 8u) || (uint32_t)(NPU(0x00c) - begin) > 5000000u)
            stop(UINT32_C(0xbad05301));
    }
}

int main(void)
{
    SOC_LED_OVERRIDE = 1;
    for (unsigned frame = 0; frame < 2; ++frame) {
        SOC_LED_VALUE = UINT32_C(0x53000010) + frame;
        if (NPU(0) != UINT32_C(0x50313700) || (NPU(4) & 31u))
            stop(UINT32_C(0xbad05302));
        if (crc_words(UINT32_C(0x94000000), 128) != REARM_WEIGHT_CRC)
            stop(UINT32_C(0xbad05303));
        __asm__ volatile("fence iorw,iorw" ::: "memory");
        NPU(8) = 1;
        wait_status(2);
        NPU(8) = 2;
        wait_status(4);
        if (NPU(0x018) != 44236800u || NPU(0x01c) != 117964800u)
            stop(UINT32_C(0xbad05304));
        if (crc_words(UINT32_C(0x91140100), 16) != REARM_OUTPUT_CRC)
            stop(UINT32_C(0xbad05305));
        SOC_IRQ_CLEAR = SOC_IRQ_NPU;
        SOC_IRQ_EOI = 1;
        __asm__ volatile("fence iorw,iorw" ::: "memory");
        if (SOC_IRQ_PENDING & SOC_IRQ_NPU)
            stop(UINT32_C(0xbad05306));
        if (frame == 0) {
            // Verification-only supervisor sees this GPIO request. No new
            // production MMIO register or software rearm API is implied.
            SOC_LED_VALUE = UINT32_C(0x53000020);
            unsigned budget = 100000;
            while (NPU(4) & 1u)
                if (!--budget) stop(UINT32_C(0xbad05307));
        }
    }
    stop(UINT32_C(0x600d5300));
    return 0;
}
