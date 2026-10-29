#include <stdint.h>
#include "ff.h"
#include "soc.h"
#include "c10_payload.h"
#include "segment_window_config.h"

static void stop(uint32_t marker)
{
    SOC_LED_VALUE = marker;
    for (;;) __asm__ volatile("nop");
}

int main(void)
{
    FATFS fs;
    const struct c10_payload_segment segments[] = {
        {512u, C10_PAYLOAD_DATA}, {130560u, C10_PAYLOAD_ZERO},
        {2560u, C10_PAYLOAD_DATA}
    };
    SOC_LED_OVERRIDE = 1;
    SOC_LED_VALUE = UINT32_C(0x57000001);
    if (f_mount(&fs, "0:", 1) != FR_OK) stop(UINT32_C(0xbad05704));
    SOC_LED_VALUE = UINT32_C(0x57000002);
    int result = c10_payload_load_segments_window("0:/C10/MODEL.SEG",
        WINDOW_FILE_OFFSET, MODEL_FILE_BYTES, UINT32_C(0x04000000),
        WINDOW_LOGICAL_BYTES, WINDOW_LOGICAL_CRC, segments, 3u);
    if (result == C10_PAYLOAD_CRC_ERROR) stop(UINT32_C(0xbad05706));
    if (result != C10_PAYLOAD_OK) stop(UINT32_C(0xbad05705));
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    SOC_LED_VALUE = UINT32_C(0x57000003);
    if (f_mount(0, "0:", 0) != FR_OK) stop(UINT32_C(0xbad05707));
    stop(UINT32_C(0x600d5700));
    return 0;
}
