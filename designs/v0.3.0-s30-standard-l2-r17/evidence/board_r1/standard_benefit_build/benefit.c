#include <stdint.h>
#include "console.h"

/* Controlled data reuse test; maintenance outside timing. */
#define WORDS 8192u
static volatile uint32_t *const data = (volatile uint32_t *)0x86000000u;
static __attribute__((always_inline)) inline uint64_t counter(int instret)
{
    uint32_t hi, lo, again;
    do {
        if (instret) {
            __asm__ volatile("csrr %0,0xb82" : "=r"(hi) :: "memory");
            __asm__ volatile("csrr %0,0xb02" : "=r"(lo) :: "memory");
            __asm__ volatile("csrr %0,0xb82" : "=r"(again) :: "memory");
        } else {
            __asm__ volatile("csrr %0,0xb80" : "=r"(hi) :: "memory");
            __asm__ volatile("csrr %0,0xb00" : "=r"(lo) :: "memory");
            __asm__ volatile("csrr %0,0xb80" : "=r"(again) :: "memory");
        }
    } while (hi != again);
    return ((uint64_t)hi << 32) | lo;
}
static void hex64(uint64_t value)
{
    console_puthex32((uint32_t)(value >> 32));
    console_puthex32((uint32_t)value);
}
static void check(uint32_t sum, uint32_t expected)
{
    if (sum != expected) {
        console_puts("L2_BENEFIT_FAIL\r\n");
        for (;;) {}
    }
}
int main(void)
{
    uint32_t i, sample, warm, sum, expected = 0;
    console_puts("L2_STANDARD_BENEFIT_V1 bytes=00008000\r\n");
    for (i = 0; i < WORDS; ++i) {
        uint32_t value = i * 73u + UINT32_C(0x138461b5);
        data[i] = value;
        expected += value;
    }
    for (i = 0; i < 6144; ++i) ((volatile uint32_t *)0x86100000u)[i] = i;
    for (sample = 0; sample < 8; ++sample) {
        uint32_t cold = (sample ^ (sample >> 1)) & 1u;
        uint64_t r0, c0, c1, r1;
        __asm__ volatile("csrw 0x3a0,zero\nfence rw,rw" ::: "memory");
        for (warm = 0; warm < 3; ++warm) {
            sum = 0;
            for (i = 0; i < WORDS; ++i) sum += data[i];
            check(sum, expected);
        }
        /* Evict L1 with 24KiB: combined data footprint is below 64KiB L2. */
        volatile uint32_t *thrash = (volatile uint32_t *)0x86100000u;
        sum = 0;
        for (i = 0; i < 6144; ++i) sum += thrash[i];
        __asm__ volatile("" :: "r"(sum) : "memory");
        for (i = 0; i < WORDS * 4; i += 32) {
            uintptr_t address = (cold ? 0x86000000u : 0x86180000u) + i;
            __asm__ volatile("csrw 0x3a2,%0\nfence rw,rw" :: "r"(address) : "memory");
        }
        for (i = 0; i < 4096; ++i) __asm__ volatile("nop");
        r0 = counter(1); c0 = counter(0);
        sum = 0;
        for (i = 0; i < WORDS; ++i) sum += data[i];
        c1 = counter(0); r1 = counter(1);
        check(sum, expected);
        console_puts("L2_SAMPLE index="); console_puthex32(sample);
        console_puts(" cold="); console_puthex32(cold);
        console_puts(" cycles="); hex64(c1-c0);
        console_puts(" retired_bracket="); hex64(r1-r0);
        console_puts(" checksum="); console_puthex32(sum);
        console_puts("\r\n");
    }
    console_puts("L2_BENEFIT_PASS\r\n");
    for (;;) {}
}
