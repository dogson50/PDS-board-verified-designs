# 0 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\memory.c"
# 0 "<built-in>"
# 0 "<command-line>"
# 1 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\memory.c"




# 1 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 1 3 4
# 160 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4

# 160 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
typedef int ptrdiff_t;
# 229 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
typedef unsigned int size_t;
# 344 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
typedef int wchar_t;
# 440 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
typedef struct {
  long long __max_align_ll __attribute__((__aligned__(__alignof__(long long))));
  long double __max_align_ld __attribute__((__aligned__(__alignof__(long double))));
# 451 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
} max_align_t;
# 465 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
  typedef __typeof__(nullptr) nullptr_t;
# 6 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\memory.c" 2


# 7 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\memory.c"
void *memset(void *destination, int value, size_t count)
{
    unsigned char *bytes = (unsigned char *)destination;
    unsigned char fill = (unsigned char)value;

    while (count-- != 0u) {
        *bytes++ = fill;
    }
    return destination;
}

void *memcpy(void *destination, const void *source, size_t count)
{
    unsigned char *dst = (unsigned char *)destination;
    const unsigned char *src = (const unsigned char *)source;

    while (count-- != 0u) {
        *dst++ = *src++;
    }
    return destination;
}

int memcmp(const void *left, const void *right, size_t count)
{
    const unsigned char *a = (const unsigned char *)left;
    const unsigned char *b = (const unsigned char *)right;

    while (count-- != 0u) {
        if (*a != *b) {
            return (*a < *b) ? -1 : 1;
        }
        ++a;
        ++b;
    }
    return 0;
}

char *strchr(const char *text, int character)
{
    char wanted = (char)character;

    while (*text != '\0') {
        if (*text == wanted) {
            return (char *)text;
        }
        ++text;
    }
    return (wanted == '\0') ? (char *)text : (char *)0;
}
