#include <stdint.h>
#include "ff.h"
#include "soc.h"
#include "c10_payload.h"
#include "slice_config.h"

#define NPU(off) (*(volatile uint32_t *)(UINT32_C(0x10003000) + (off)))

static void stop(uint32_t marker)
{
    SOC_LED_VALUE = marker;
    for (;;) __asm__ volatile("nop");
}

int main(void)
{
    FATFS fs;
    const struct c10_payload_segment segments[] = {
        {1024u, C10_PAYLOAD_DATA}, {512u, C10_PAYLOAD_ZERO}
    };
    SOC_LED_OVERRIDE = 1;
    SOC_LED_VALUE = UINT32_C(0x54000001);
    if (f_mount(&fs, "0:", 1) != FR_OK) stop(UINT32_C(0xbad05404));
    SOC_LED_VALUE = UINT32_C(0x54000002);
    int result = c10_payload_load_segments("0:/C10/MODEL.SEG",
        UINT32_C(0x04000000), 1536u, SLICE_CRC, segments, 2u);
    if (result == C10_PAYLOAD_CRC_ERROR) stop(UINT32_C(0xbad05406));
    if (result != C10_PAYLOAD_OK) stop(UINT32_C(0xbad05405));
    if (f_mount(0, "0:", 0) != FR_OK) stop(UINT32_C(0xbad05407));
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    SOC_LED_VALUE = UINT32_C(0x54000003);
    if (NPU(0) != UINT32_C(0x50313700)) stop(UINT32_C(0xbad05408));
    NPU(8) = 1u;
    uint32_t begin = NPU(0x00c);
    while (!(NPU(4) & 2u)) {
        if ((NPU(4) & 8u) || (uint32_t)(NPU(0x00c) - begin) > 5000000u)
            stop(UINT32_C(0xbad05409));
    }
    if (NPU(0x018) != 44236800u || NPU(0x020) != 1024u)
        stop(UINT32_C(0xbad0540a));
    volatile const uint32_t *output = (volatile const uint32_t *)UINT32_C(0x91140100);
    uint32_t crc = UINT32_C(0xffffffff);
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    for (unsigned i = 0; i < 16; ++i) {
        uint32_t word = output[i];
        for (unsigned b = 0; b < 4; ++b) {
            crc ^= word & 255u;
            word >>= 8;
            for (unsigned bit = 0; bit < 8; ++bit)
                crc = (crc >> 1) ^ ((0u - (crc & 1u)) & UINT32_C(0xedb88320));
        }
    }
    if (~crc != OUTPUT_CRC) stop(UINT32_C(0xbad0540b));
    stop(UINT32_C(0x600d5400));
    return 0;
}
