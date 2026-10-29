/* Exact c10_payload.c CRC is included with the compiler -include option. */
#include "soc.h"
#include "model_seek_config.h"

static void stop(uint32_t code)
{
    SOC_LED_VALUE = code;
    for (;;) __asm__ volatile("nop");
}

int main(void)
{
    FATFS fs;
    FIL file;
    const uint32_t offsets[2] = {MODEL_WEIGHT_OFFSET, MODEL_TAIL_OFFSET};
    const uint32_t crcs[2] = {MODEL_WEIGHT_CRC, MODEL_TAIL_CRC};
    SOC_LED_OVERRIDE = 1;
    SOC_LED_VALUE = UINT32_C(0x56000001);
    if (f_mount(&fs, "0:", 1) != FR_OK ||
        f_open(&file, "0:/C10/MODEL.SEG", FA_READ) != FR_OK)
        stop(UINT32_C(0xbad05604));
    if (f_size(&file) != MODEL_FILE_BYTES) stop(UINT32_C(0xbad05607));
    SOC_LED_VALUE = UINT32_C(0x56000002);
    for (uint32_t part = 0; part < 2; ++part) {
        UINT received = 0;
        uint32_t cpu = UINT32_C(0x94020600) + part * 4096u;
        if (f_lseek(&file, offsets[part]) != FR_OK || f_tell(&file) != offsets[part])
            stop(UINT32_C(0xbad05608));
        __asm__ volatile("fence iorw,iorw" ::: "memory");
        if (f_read(&file, (void *)(uintptr_t)cpu, 4096u, &received) != FR_OK || received != 4096u)
            stop(UINT32_C(0xbad05605));
        __asm__ volatile("fence iorw,iorw" ::: "memory");
        uint32_t crc = c10_crc32_update(~0u, (const uint8_t *)(uintptr_t)cpu, 4096u) ^ ~0u;
        if (crc != crcs[part]) stop(UINT32_C(0xbad05606));
        SOC_LED_VALUE = UINT32_C(0x56000003) + part;
    }
    if (f_tell(&file) != MODEL_FILE_BYTES) stop(UINT32_C(0xbad05609));
    UINT received = 1;
    if (f_read(&file, (void *)(uintptr_t)UINT32_C(0x94020600), 1u, &received) != FR_OK || received)
        stop(UINT32_C(0xbad0560a));
    if (f_close(&file) != FR_OK || f_mount(0, "0:", 0) != FR_OK)
        stop(UINT32_C(0xbad0560b));
    stop(UINT32_C(0x600d5600));
    return 0;
}
