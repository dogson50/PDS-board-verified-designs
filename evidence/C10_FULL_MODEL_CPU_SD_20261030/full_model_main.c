#include <stdint.h>
#include "ff.h"
#include "soc.h"
#include "c10_payload.h"

static void stop(uint32_t marker)
{
    SOC_LED_VALUE = marker;
    for (;;) __asm__ volatile("nop");
}

static void load(enum c10_payload_model_part part, uint32_t stage)
{
    SOC_LED_VALUE = UINT32_C(0x58000000) | stage;
    int result = c10_payload_load_model_part("0:/C10/MODEL.SEG", part);
    if (result != C10_PAYLOAD_OK)
        stop(UINT32_C(0xbad05800) | (stage << 4) | (uint32_t)(-result & 15));
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    SOC_LED_VALUE = UINT32_C(0x58000100) | stage;
}

int main(void)
{
    FATFS fs;
    SOC_LED_OVERRIDE = 1;
    SOC_LED_VALUE = UINT32_C(0x58000000);
    if (f_mount(&fs, "0:", 1) != FR_OK) stop(UINT32_C(0xbad05804));
    load(C10_PAYLOAD_WEIGHTS, 1u);
    load(C10_PAYLOAD_CAMERA, 2u);
    load(C10_PAYLOAD_SCRATCH, 3u);
    if (f_mount(0, "0:", 0) != FR_OK) stop(UINT32_C(0xbad05807));
    stop(UINT32_C(0x600d5800));
    return 0;
}
