#include <stdint.h>
#include "c10_payload.h"
#include "sdio.h"
#include "soc.h"
#include "payload_config.h"
#define NPU(offset) (*(volatile uint32_t *)(UINT32_C(0x10003000)+(offset)))
static void stop(uint32_t marker) {
    SOC_LED_VALUE=marker;
    for(;;) __asm__ volatile("nop");
}
int main(void) {
    uint32_t crc=UINT32_C(0xffffffff),address=0,begin;
    volatile const uint8_t *data;
    SOC_LED_OVERRIDE=1;SOC_LED_VALUE=UINT32_C(0x52000001);
    if(c10_payload_cpu_alias(UINT32_C(0x04000000),512,&address)) stop(UINT32_C(0xbad00001));
    if(sdio_init(UINT32_C(1000000))!=SDIO_OK) stop(UINT32_C(0xbad00004));
    SOC_LED_VALUE=UINT32_C(0x52000002);
    if(c10_payload_load_sd(PAYLOAD_LBA,UINT32_C(0x04000000),512,UINT32_C(1000000))) stop(UINT32_C(0xbad00005));
    data=(volatile const uint8_t *)(uintptr_t)address;
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    for(unsigned i=0;i<512;i++) {
        crc^=data[i];
        for(unsigned b=0;b<8;b++) crc=(crc>>1)^((0u-(crc&1u))&UINT32_C(0xedb88320));
    }
    if((crc^UINT32_C(0xffffffff))!=PAYLOAD_CRC) stop(UINT32_C(0xbad00006));
    SOC_LED_VALUE=UINT32_C(0x52000003);
    if(NPU(0)!=UINT32_C(0x50313700)) stop(UINT32_C(0xbad00007));
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    NPU(8)=1;begin=NPU(0x00c);
    while(!(NPU(4)&2)) {
        if((NPU(4)&8) || (uint32_t)(NPU(0x00c)-begin)>UINT32_C(5000000)) stop(UINT32_C(0xbad00008));
    }
    if(NPU(0x018)!=44236800 || NPU(0x020)!=1024) stop(UINT32_C(0xbad00009));
    stop(UINT32_C(0x600d5200));
    return 0;
}
