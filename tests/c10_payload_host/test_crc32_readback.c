/* Compile with -include the exact loader under test to exercise its CRC. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

static uint32_t reference(uint32_t crc, const uint8_t *p, uint32_t bytes)
{
    while (bytes-- != 0u) {
        crc ^= *p++;
        for (unsigned bit = 0; bit < 8; ++bit)
            crc = (crc >> 1) ^ ((0u - (crc & 1u)) & UINT32_C(0xedb88320));
    }
    return crc;
}

static unsigned checks;
static void check(const uint8_t *p, uint32_t n, uint32_t seed)
{
    uint32_t expected = reference(seed, p, n);
    uint32_t actual = c10_crc32_update(seed, p, n);
    if (actual != expected) {
        fprintf(stderr, "CRC mismatch length=%u seed=%08x got=%08x expected=%08x\n",
                n, seed, actual, expected);
        exit(1);
    }
    ++checks;
}

int main(void)
{
    uint8_t data[1032];
    for (unsigned i = 0; i < sizeof data; ++i)
        data[i] = (uint8_t)((i * 43u) ^ (i >> 2));
    if ((c10_crc32_update(~0u, (const uint8_t *)"123456789", 9) ^ ~0u)
            != UINT32_C(0xcbf43926))
        return 1;
    for (unsigned offset = 0; offset < 4; ++offset)
        for (unsigned n = 0; n <= 1024; ++n) {
            check(data + offset, n, ~0u);
            check(data + offset, n, UINT32_C(0x01234567));
        }
    long page = sysconf(_SC_PAGESIZE);
    if (page <= 0) return 2;
    uint8_t *p = mmap(NULL, (size_t)page * 2u, PROT_READ | PROT_WRITE,
                      MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED || mprotect(p + page, (size_t)page, PROT_NONE) != 0)
        return 2;
    for (unsigned i = 0; i < (unsigned)page; ++i) p[i] = (uint8_t)(i * 17u);
    for (unsigned n = 0; n <= (unsigned)page; n += 17u)
        check(p + page - n, n, ~0u);
    check(p, (uint32_t)page, ~0u);
    munmap(p, (size_t)page * 2u);
    printf("CRC32_READBACK_ORACLE_GUARD_PASS checks=%u\n", checks);
    return 0;
}
