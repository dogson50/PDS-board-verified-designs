/* The exact production loader is included by the compiler, not duplicated. */
#include "crc_config.h"

#define CRC_LED (*(volatile uint32_t *)UINT32_C(0x10002000))
int main(void)
{
    *(volatile uint32_t *)UINT32_C(0x10002004) = 1u;
    CRC_LED = UINT32_C(0x55000001);
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    uint32_t crc = c10_crc32_update(~0u,
        (const uint8_t *)(uintptr_t)UINT32_C(0x94020600), 4096u) ^ ~0u;
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    CRC_LED = UINT32_C(0x55000002);
    CRC_LED = crc;
    CRC_LED = crc == CRC_EXPECTED ? UINT32_C(0x600d5500) : UINT32_C(0xbad05506);
    for (;;) __asm__ volatile("nop");
}
