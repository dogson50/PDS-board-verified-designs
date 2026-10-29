#include <stdint.h>
#include "c10_payload.h"
#include "sdio.h"
#include "soc.h"
#include "payload_config.h"

static void stop(uint32_t marker)
{
    SOC_LED_VALUE = marker;
    for (;;) __asm__ volatile("nop");
}

int main(void)
{
    uint32_t address = 0;
    uint32_t crc = UINT32_C(0xffffffff);
    volatile const uint8_t *data;
    SOC_LED_OVERRIDE = 1;
    SOC_LED_VALUE = UINT32_C(0x51000001);
    if (c10_payload_cpu_alias(SOC_C10_FEATURE_OFFSET, PAYLOAD_BYTES, &address))
        stop(UINT32_C(0xbad00001));
    /* Reject invalid ranges before issuing any SD command. */
    if (c10_payload_load_sd(PAYLOAD_LBA, SOC_C10_FEATURE_OFFSET + 1u,
                            PAYLOAD_BYTES, 1000u) != C10_PAYLOAD_BAD_ALIGNMENT)
        stop(UINT32_C(0xbad00002));
    if (c10_payload_cpu_alias(UINT32_C(0x08000000), 512u, 0) != C10_PAYLOAD_BAD_RANGE)
        stop(UINT32_C(0xbad00003));
    if (sdio_init(UINT32_C(1000000)) != SDIO_OK)
        stop(UINT32_C(0xbad00004));
    SOC_LED_VALUE = UINT32_C(0x51000002);
    if (c10_payload_load_sd(PAYLOAD_LBA, SOC_C10_FEATURE_OFFSET,
                            PAYLOAD_BYTES, UINT32_C(1000000)) != C10_PAYLOAD_OK)
        stop(UINT32_C(0xbad00005));
    SOC_LED_VALUE = UINT32_C(0x51000003);
    data = (volatile const uint8_t *)(uintptr_t)address;
    /* The alias is outside all cacheable windows. Fence orders the reads;
       it is not being used as a cache flush. */
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    for (uint32_t i = 0; i < PAYLOAD_BYTES; ++i) {
        crc ^= data[i];
        for (uint32_t bit = 0; bit < 8u; ++bit)
            crc = (crc >> 1) ^ ((0u - (crc & 1u)) & UINT32_C(0xedb88320));
    }
    SOC_LED_VALUE = crc ^ UINT32_C(0xffffffff);
    if ((crc ^ UINT32_C(0xffffffff)) != PAYLOAD_CRC)
        stop(UINT32_C(0xbad00006));
    stop(UINT32_C(0x600d5100));
    return 0;
}
