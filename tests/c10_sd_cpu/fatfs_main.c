#include <stdint.h>
#include "ff.h"
#include "soc.h"
#include "c10_payload.h"
#include "slice_config.h"

static void stop(uint32_t marker)
{
    SOC_LED_VALUE = marker;
    for (;;) __asm__ volatile("nop");
}

int main(void)
{
    FATFS fs;
    const struct c10_payload_segment segments[] = {
        {SLICE_DATA_BYTES, C10_PAYLOAD_DATA},
        {SLICE_ZERO_BYTES, C10_PAYLOAD_ZERO},
    };
    SOC_LED_OVERRIDE = 1;
    SOC_LED_VALUE = UINT32_C(0x52000001);
    if (f_mount(&fs, "0:", 1) != FR_OK)
        stop(UINT32_C(0xbad05204));
    SOC_LED_VALUE = UINT32_C(0x52000002);
    int result = c10_payload_load_segments("0:/C10/MODEL.SEG", SLICE_OFFSET,
        SLICE_BYTES, SLICE_CRC, segments, 2u);
    if (result == C10_PAYLOAD_CRC_ERROR)
        stop(UINT32_C(0xbad05206));
    if (result != C10_PAYLOAD_OK)
        stop(UINT32_C(0xbad05205));
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    SOC_LED_VALUE = UINT32_C(0x52000003);
    if (f_mount(0, "0:", 0) != FR_OK)
        stop(UINT32_C(0xbad05207));
    stop(UINT32_C(0x600d5200));
    return 0;
}
