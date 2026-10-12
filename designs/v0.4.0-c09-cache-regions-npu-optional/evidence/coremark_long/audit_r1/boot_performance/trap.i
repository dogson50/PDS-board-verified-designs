# 0 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\trap.c"
# 0 "<built-in>"
# 0 "<command-line>"
# 1 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\trap.c"
# 1 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdint.h" 1 3 4
# 14 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdint.h" 3 4
# 1 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdint-gcc.h" 1 3 4
# 34 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdint-gcc.h" 3 4

# 34 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdint-gcc.h" 3 4
typedef signed char int8_t;


typedef short int int16_t;


typedef long int int32_t;


typedef long long int int64_t;


typedef unsigned char uint8_t;


typedef short unsigned int uint16_t;


typedef long unsigned int uint32_t;


typedef long long unsigned int uint64_t;




typedef signed char int_least8_t;
typedef short int int_least16_t;
typedef long int int_least32_t;
typedef long long int int_least64_t;
typedef unsigned char uint_least8_t;
typedef short unsigned int uint_least16_t;
typedef long unsigned int uint_least32_t;
typedef long long unsigned int uint_least64_t;



typedef int int_fast8_t;
typedef int int_fast16_t;
typedef int int_fast32_t;
typedef long long int int_fast64_t;
typedef unsigned int uint_fast8_t;
typedef unsigned int uint_fast16_t;
typedef unsigned int uint_fast32_t;
typedef long long unsigned int uint_fast64_t;




typedef int intptr_t;


typedef unsigned int uintptr_t;




typedef long long int intmax_t;
typedef long long unsigned int uintmax_t;
# 15 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdint.h" 2 3 4
# 2 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\trap.c" 2
# 1 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\console.h" 1







# 7 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\console.h"
void console_putc(char value);
void console_puts(const char *text);
void console_puthex32(uint32_t value);
void console_delay(void);
# 3 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\trap.c" 2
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
