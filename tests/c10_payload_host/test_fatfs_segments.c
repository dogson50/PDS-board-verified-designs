#define _GNU_SOURCE
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>

#include "ff.h"
#include "sdio.h"
#include "c10_model_segments.h"

/* Virtual FAT16 card, deliberately fragmented: consecutive file clusters
 * occupy physical clusters 4,6,8,... . The production ff.c and diskio.c
 * resolve the chain; only the physical SD transport is a host fixture. */
enum { TOTAL_SECTORS = 131072, FAT_SECTORS = 64, ROOT_SECTOR = 129,
       DATA_SECTOR = 161, CLUSTER_SECTORS = 8, LOGICAL_BYTES = 72378368 };
static FILE *compact;
static uint32_t compact_bytes, dma_calls, pio_calls, sectors_read, fragmented;
static uint32_t previous_lba;
static int inject_corruption, inject_zero_corruption, injected;

static void put16(uint8_t *p, uint32_t v) { p[0] = v; p[1] = v >> 8; }
static void put32(uint8_t *p, uint32_t v) { put16(p, v); put16(p + 2, v >> 16); }

static void entry(uint8_t *p, const char *name, uint8_t attr,
                  uint16_t cluster, uint32_t bytes)
{
    memcpy(p, name, 11); p[11] = attr;
    put16(p + 26, cluster); put32(p + 28, bytes);
}

static int card_sector(uint32_t lba, uint8_t *p)
{
    uint32_t clusters = (compact_bytes + 4095u) / 4096u;
    memset(p, 0, 512);
    if (lba >= TOTAL_SECTORS) return SDIO_BAD_PARAM;
    if (lba == 0) {
        p[0] = 0xeb; p[1] = 0x3c; p[2] = 0x90;
        memcpy(p + 3, "C10TEST ", 8);
        put16(p + 11, 512); p[13] = CLUSTER_SECTORS;
        put16(p + 14, 1); p[16] = 2; put16(p + 17, 512);
        p[21] = 0xf8; put16(p + 22, FAT_SECTORS);
        put32(p + 32, TOTAL_SECTORS); p[38] = 0x29;
        memcpy(p + 54, "FAT16   ", 8); p[510] = 0x55; p[511] = 0xaa;
    } else if (lba >= 1 && lba < ROOT_SECTOR) {
        uint32_t first = ((lba - 1) % FAT_SECTORS) * 256;
        for (uint32_t i = 0; i < 256; ++i) {
            uint32_t cluster = first + i, next = 0;
            if (cluster == 0) next = 0xfff8;
            else if (cluster == 1 || cluster == 2) next = 0xffff;
            else if (cluster >= 4 && (cluster % 2) == 0 &&
                     (cluster - 4) / 2 < clusters)
                next = (cluster - 4) / 2 + 1 == clusters ? 0xffff : cluster + 2;
            put16(p + i * 2, next);
        }
    } else if (lba == ROOT_SECTOR) {
        entry(p, "C10        ", 0x10, 2, 0);
    } else if (lba == DATA_SECTOR) {
        entry(p, "MODEL   SEG", 0x20, 4, compact_bytes);
    } else if (lba >= DATA_SECTOR) {
        uint32_t cluster = 2 + (lba - DATA_SECTOR) / CLUSTER_SECTORS;
        uint32_t in_cluster = (lba - DATA_SECTOR) % CLUSTER_SECTORS;
        if (cluster >= 4 && cluster % 2 == 0) {
            uint32_t offset = (cluster - 4) / 2 * 4096 + in_cluster * 512;
            if (offset < compact_bytes) {
                if (fseek(compact, offset, SEEK_SET) != 0 || fread(p, 1, 512, compact) != 512)
                    return SDIO_ERROR;
            }
        }
    }
    return SDIO_OK;
}

int sdio_init(uint32_t polls) { return polls ? SDIO_OK : SDIO_TIMEOUT; }
uint32_t sdio_card_type(void) { return 3; }
int sdio_read(uint32_t lba, uint32_t count, uint8_t *dst, uint32_t polls)
{
    if (!polls || !count) return SDIO_BAD_PARAM;
    ++pio_calls;
    for (uint32_t i = 0; i < count; ++i) {
        int result = card_sector(lba + i, dst + i * 512);
        if (result) return result;
    }
    return SDIO_OK;
}

int sdio_read_to_ddr(uint32_t lba, uint32_t count, uint32_t addr, uint32_t polls)
{
    if (!polls || !count || count > 8 || addr < 0x92800000u ||
        (uint64_t)addr + count * 512u > 0x96d06800u) return SDIO_BAD_PARAM;
    if (dma_calls && lba != previous_lba) ++fragmented;
    previous_lba = lba + count;
    ++dma_calls; sectors_read += count;
    for (uint32_t i = 0; i < count; ++i) {
        int result = card_sector(lba + i, (uint8_t *)(uintptr_t)(addr + i * 512));
        if (result) return result;
    }
    if (inject_corruption && !injected) {
        *(uint8_t *)(uintptr_t)(addr + 17) ^= 1; injected = 1;
    }
    if (inject_zero_corruption && !injected && addr >= 0x94000000u) {
        /* Scratch is an earlier ZERO extent, already physically cleared. */
        *(uint8_t *)(uintptr_t)0x93000000u = 1; injected = 1;
    }
    return SDIO_OK;
}

static int run(const char *mode, int expected)
{
    FATFS fs;
    struct timespec start, end;
    memset((void *)(uintptr_t)0x92800000u, 0xa5, LOGICAL_BYTES);
    dma_calls = pio_calls = sectors_read = fragmented = previous_lba = 0;
    injected = 0;
    if (f_mount(&fs, "0:", 1) != FR_OK) return 1;
    clock_gettime(CLOCK_MONOTONIC, &start);
    int result = c10_payload_load_segments("0:/C10/MODEL.SEG", 0x02800000u,
        LOGICAL_BYTES, C10_MODEL_LOGICAL_CRC, c10_model_segments, C10_MODEL_SEGMENT_COUNT);
    clock_gettime(CLOCK_MONOTONIC, &end);
    printf("FATFS_SEGMENT mode=%s result=%d expected=%d dma=%u pio=%u sectors=%u fragmented=%u seconds=%.6f\n",
        mode, result, expected, dma_calls, pio_calls, sectors_read, fragmented,
        end.tv_sec - start.tv_sec + (end.tv_nsec - start.tv_nsec) * 1e-9);
    f_mount(NULL, "0:", 0);
    return result != expected || !dma_calls || !pio_calls || fragmented < 1000;
}

int main(int argc, char **argv)
{
    uint8_t bytes[4096];
    uint32_t offset = 0;
    int failed = 0;
    if (argc != 3) return 2;
    compact = fopen(argv[1], "rb");
    FILE *dense = fopen(argv[2], "rb");
    if (!compact || !dense) return 2;
    fseek(compact, 0, SEEK_END); compact_bytes = (uint32_t)ftell(compact);
    if (compact_bytes != 18342912u) return 2;
    void *mapped = mmap((void *)(uintptr_t)0x92800000u, LOGICAL_BYTES,
        PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (mapped == MAP_FAILED) { perror("DDR map"); return 2; }
    failed |= run("nominal", C10_PAYLOAD_OK);
    while (offset < LOGICAL_BYTES) {
        uint32_t n = LOGICAL_BYTES - offset;
        if (n > sizeof bytes) n = sizeof bytes;
        if (fread(bytes, 1, n, dense) != n ||
            memcmp(bytes, (uint8_t *)mapped + offset, n) != 0) { failed = 1; break; }
        offset += n;
    }
    printf("FATFS_FULL_DDR_BYTES=%u expected=%u\n", offset, LOGICAL_BYTES);
    inject_corruption = 1;
    failed |= run("data_corruption", C10_PAYLOAD_CRC_ERROR);
    inject_corruption = 0; inject_zero_corruption = 1;
    failed |= run("zero_hole_corruption", C10_PAYLOAD_CRC_ERROR);
    printf("C10_SEGMENT_REAL_FATFS_HOST=%s NOT_RTL_NOT_BOARD\n", failed ? "FAIL" : "PASS");
    fclose(compact); fclose(dense); munmap(mapped, LOGICAL_BYTES);
    return failed ? 1 : 0;
}
