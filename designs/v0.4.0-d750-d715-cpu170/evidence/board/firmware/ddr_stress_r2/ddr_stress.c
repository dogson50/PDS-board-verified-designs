#include <stdint.h>
#include "console.h"
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define MAINT 0x10004000u
#define BASE 0x86000000u
#define BYTES 0x00100000u
static void fence(void) { __asm__ volatile("fence iorw,iorw" ::: "memory"); }
static void fail(uint32_t code,uint32_t address,uint32_t actual,uint32_t expected) {
    console_puts("DDR_STRESS_FAIL code=");console_puthex32(code);
    console_puts(" address=");console_puthex32(address);
    console_puts(" actual=");console_puthex32(actual);
    console_puts(" expected=");console_puthex32(expected);console_puts("\r\n");
    for(;;){}
}
static uint32_t pattern(uint32_t index,uint32_t round) {
    if(round==0)return 0;
    if(round==1)return 0xffffffffu;
    uint32_t v=(index*0x9e3779b9u)^(index>>3)^0x5a3cc3a5u;
    return round==2?v:~v;
}
static void flush_to_ddr(uint32_t address) {
    fence();
    /* This CSR processes both 32-byte L2 halves of one 64-byte L1 line. */
    REG(MAINT)=address;REG(MAINT+4)=3;fence();
    uint32_t remaining=100000,s;
    do {s=REG(MAINT+8);if(!remaining--)fail(2,address,s,2);}while(s&1);
    if((s&14)!=2)fail(3,address,s,2);
    fence();
}
int main(void) {
    console_puts("DDR_STRESS_BEGIN base=86000000 bytes=00100000 rounds=00000004\r\n");
    if(REG(MAINT+12)!=0x44324d31)fail(1,MAINT+12,REG(MAINT+12),0x44324d31);
    uint32_t initial=REG(MAINT+16);
    volatile uint32_t *mem=(volatile uint32_t *)BASE;
    for(uint32_t round=0;round<4;round++) {
        for(uint32_t i=0;i<BYTES/4;i++)mem[i]=pattern(i,round);
        /* D635 does not execute cbo.flush. Evict its 16 KiB, four-way L1
         * with a disjoint 256 KiB sequential sweep. FENCE.I drains any
         * remaining dirty L1 lines before L2 is cleaned and invalidated. */
        volatile uint32_t *evict=(volatile uint32_t *)0x87000000u;
        for(uint32_t i=0;i<0x40000u/4;i++)evict[i]=i^round;
        __asm__ volatile("fence rw,rw\nfence.i" ::: "memory");
        for(uint32_t addr=BASE;addr<BASE+BYTES;addr+=64)flush_to_ddr(addr);
        uint32_t checksum=0;
        for(uint32_t i=0;i<BYTES/4;i++) {
            uint32_t value=mem[i],expected=pattern(i,round);
            if(value!=expected)fail(4,BASE+i*4,value,expected);
            checksum+=value;
        }
        console_puts("DDR_STRESS_ROUND_PASS round=");console_puthex32(round);
        console_puts(" checksum=");console_puthex32(checksum);console_puts("\r\n");
    }
    uint32_t completed=REG(MAINT+16)-initial;
    if(completed!=4*(BYTES/64))fail(5,MAINT+16,completed,4*(BYTES/64));
    console_puts("DDR_STRESS_PASS maintenance_commands=");console_puthex32(completed);console_puts("\r\n");
    return 0;
}
