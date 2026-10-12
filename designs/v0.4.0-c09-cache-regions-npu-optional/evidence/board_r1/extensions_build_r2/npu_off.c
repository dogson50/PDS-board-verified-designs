#include <stdint.h>
#include "console.h"
volatile uint32_t trap_count,trap_cause,trap_value;
int main(void) {
    uint32_t i,x;
    console_puts("NPU_DISABLED_TEST_BEGIN\r\n");
    for(i=0;i<16;++i) {
        uintptr_t a=0x10003000u+4*i;
        __asm__ volatile("lw %0,0(%1)" : "=r"(x) : "r"(a) : "memory");
        (void)x;
        if(trap_count!=2*i+1 || trap_cause!=5 || trap_value!=a)goto fail;
        __asm__ volatile("sw %0,0(%1)" :: "r"(i),"r"(a) : "memory");
        if(trap_count!=2*i+2 || trap_cause!=7 || trap_value!=a)goto fail;
    }
    console_puts("NPU_DISABLED_PASS loads=16 stores=16\r\n");
    for(;;){}
fail:
    console_puts("NPU_DISABLED_FAIL count=");console_puthex32(trap_count);
    console_puts(" cause=");console_puthex32(trap_cause);
    console_puts(" value=");console_puthex32(trap_value);console_puts("\r\n");
    for(;;){}
}
