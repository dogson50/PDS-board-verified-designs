#include <stdint.h>
#include "console.h"
void boot_trap(void)
{
    uint32_t cause, pc, value;
    __asm__ volatile("csrr %0, mcause" : "=r"(cause));
    __asm__ volatile("csrr %0, mepc" : "=r"(pc));
    __asm__ volatile("csrr %0, mtval" : "=r"(value));
    console_puts("BOOT_TRAP cause="); console_puthex32(cause);
    console_puts(" pc="); console_puthex32(pc);
    console_puts(" value="); console_puthex32(value); console_puts("\r\n");
    for (;;) {}
}
