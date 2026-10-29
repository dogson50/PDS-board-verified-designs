#define _GNU_SOURCE

#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>

#include "c10_payload.h"
#include "ff.h"
#include "sdio.h"

enum {
    PAYLOAD_BYTES = 8192,
    PAYLOAD_OFFSET = 0x00400000u,
    PAYLOAD_LBA = 0x00002000u,
    HOST_MAP_BYTES = 0x00800000u
};

static uint8_t file_data[PAYLOAD_BYTES];
static uint32_t file_size_bytes;
static uint32_t dma_calls;
static uint32_t dma_sectors;
static uint32_t dma_first_lba;
static uint32_t dma_last_destination;
static int backend_error;
static int short_read;
static uint32_t close_calls;
static int seek_error, seek_short;

static uint32_t crc32_update(uint32_t crc, const uint8_t *data, uint32_t bytes)
{
    for (uint32_t i = 0; i < bytes; ++i) {
        crc ^= data[i];
        for (uint32_t bit = 0; bit < 8u; ++bit)
            crc = (crc >> 1) ^ ((0u - (crc & 1u)) & 0xedb88320u);
    }
    return crc;
}

FRESULT f_open(FIL *file, const char *path, uint8_t mode)
{
    (void)mode;
    if (file == NULL || path == NULL || strcmp(path, "C10/GRAPH74.BIN") != 0)
        return FR_NO_FILE;
    file->position = 0u;
    return FR_OK;
}

FSIZE_t f_size(const FIL *file)
{
    (void)file;
    return file_size_bytes;
}

FRESULT f_read(FIL *file, void *buffer, UINT bytes, UINT *read_bytes)
{
    uint32_t destination = (uint32_t)(uintptr_t)buffer;
    uint32_t sectors = (uint32_t)bytes / C10_PAYLOAD_SECTOR_BYTES;
    if (file == NULL || read_bytes == NULL || bytes == 0u ||
        (bytes % C10_PAYLOAD_SECTOR_BYTES) != 0u ||
        file->position + bytes > file_size_bytes)
        return FR_DISK_ERR;
    if (sdio_read_to_ddr(PAYLOAD_LBA + file->position / 512u, sectors,
                         destination, 1000u) != 0)
        return FR_DISK_ERR;
    file->position += bytes;
    *read_bytes = short_read ? bytes - 1u : bytes;
    return FR_OK;
}

FRESULT f_lseek(FIL *file, FSIZE_t offset)
{
    if (seek_error) return FR_DISK_ERR;
    if (offset > file_size_bytes) return FR_INVALID_OBJECT;
    file->position = seek_short && offset != 0u ? offset - 512u : offset;
    return FR_OK;
}

FRESULT f_close(FIL *file)
{
    (void)file;
    ++close_calls;
    return FR_OK;
}

int sdio_read_to_ddr(uint32_t lba, uint32_t sector_count,
                     uint32_t dst_addr, uint32_t timeout_polls)
{
    uint32_t source_offset;
    if (timeout_polls == 0u) return 5;
    if (backend_error) return backend_error;
    if (sector_count == 0u || sector_count > 8u || dst_addr < 0x90000000u ||
        dst_addr > 0x9fffffffU || (dst_addr & 3u) != 0u)
        return 4;
    if (lba < PAYLOAD_LBA || lba - PAYLOAD_LBA + sector_count > PAYLOAD_BYTES / 512u)
        return 4;
    source_offset = (lba - PAYLOAD_LBA) * 512u;
    memcpy((void *)(uintptr_t)dst_addr, file_data + source_offset,
           sector_count * 512u);
    if (dma_calls == 0u)
        dma_first_lba = lba;
    ++dma_calls;
    dma_sectors += sector_count;
    dma_last_destination = dst_addr;
    return 0;
}

static void reset_fixture(uint32_t size)
{
    file_size_bytes = size;
    dma_calls = 0u;
    dma_sectors = 0u;
    dma_first_lba = 0u;
    dma_last_destination = 0u;
    backend_error = 0;
    short_read = 0;
    close_calls = 0u;
    seek_error = seek_short = 0;
    for (uint32_t i = 0; i < PAYLOAD_BYTES; ++i)
        file_data[i] = (uint8_t)((i * 37u + 11u) ^ (i >> 3));
    memset((void *)(uintptr_t)(0x90000000u + PAYLOAD_OFFSET), 0,
           PAYLOAD_BYTES);
}

static int expect(const char *name, int condition)
{
    printf("PAYLOAD_TEST_%s=%s\n", name, condition ? "PASS" : "FAIL");
    return condition ? 0 : 1;
}

int main(void)
{
    void *mapped;
    int failures = 0;
    uint32_t crc;
    uint8_t *destination = (uint8_t *)(uintptr_t)(0x90000000u + PAYLOAD_OFFSET);

    mapped = mmap((void *)(uintptr_t)0x90000000u, HOST_MAP_BYTES,
                  PROT_READ | PROT_WRITE,
                  MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (mapped == MAP_FAILED) {
        fprintf(stderr, "fixed DDR mapping failed: errno=%d\n", errno);
        return 2;
    }

    failures += expect("SELF_CHECK", c10_payload_self_check() == C10_PAYLOAD_OK);

    reset_fixture(PAYLOAD_BYTES);
    crc = crc32_update(0xffffffffu, file_data, PAYLOAD_BYTES) ^ 0xffffffffu;
    failures += expect("GOOD_LOAD",
        c10_payload_load_file("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                              PAYLOAD_BYTES, crc) == C10_PAYLOAD_OK);
    failures += expect("GOOD_BYTES", memcmp(destination, file_data, PAYLOAD_BYTES) == 0);
    failures += expect("GOOD_DMA_CHUNKS",
        dma_calls == 2u && dma_sectors == 16u && dma_first_lba == PAYLOAD_LBA &&
        dma_last_destination == 0x90401000u);

    reset_fixture(PAYLOAD_BYTES);
    failures += expect("CRC_REJECT",
        c10_payload_load_file("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                              PAYLOAD_BYTES, crc ^ 1u) == C10_PAYLOAD_CRC_ERROR);

    reset_fixture(PAYLOAD_BYTES - 512u);
    failures += expect("SIZE_REJECT",
        c10_payload_load_file("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                              PAYLOAD_BYTES, crc) == C10_PAYLOAD_SIZE_ERROR &&
        dma_calls == 0u);

    reset_fixture(PAYLOAD_BYTES);
    failures += expect("MISSING_FILE_REJECT",
        c10_payload_load_file("C10/MISSING.BIN", PAYLOAD_OFFSET,
                              PAYLOAD_BYTES, crc) == C10_PAYLOAD_FILE_ERROR &&
        dma_calls == 0u && close_calls == 0u);

    reset_fixture(PAYLOAD_BYTES);
    short_read = 1;
    failures += expect("SHORT_READ_REJECT",
        c10_payload_load_file("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                              PAYLOAD_BYTES, crc) == C10_PAYLOAD_FILE_ERROR &&
        dma_calls == 1u && close_calls == 1u);

    reset_fixture(PAYLOAD_BYTES);
    backend_error = 5;
    failures += expect("FILE_BACKEND_ERROR_REJECT",
        c10_payload_load_file("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                              PAYLOAD_BYTES, crc) == C10_PAYLOAD_FILE_ERROR &&
        dma_calls == 0u && close_calls == 1u);

    reset_fixture(PAYLOAD_BYTES);
    failures += expect("DMA_TIMEOUT_REJECT",
        c10_payload_load_sd(PAYLOAD_LBA, PAYLOAD_OFFSET,
                            PAYLOAD_BYTES, 0u) == C10_PAYLOAD_BAD_RANGE && dma_calls == 0u);
    backend_error = 5;
    failures += expect("DMA_BACKEND_TIMEOUT_PROPAGATES",
        c10_payload_load_sd(PAYLOAD_LBA, PAYLOAD_OFFSET,
                            PAYLOAD_BYTES, 1000u) == 5 && dma_calls == 0u);

    reset_fixture(PAYLOAD_BYTES);
    failures += expect("ALIGNMENT_REJECT",
        c10_payload_load_file("C10/GRAPH74.BIN", PAYLOAD_OFFSET + 1u,
                              PAYLOAD_BYTES, crc) == C10_PAYLOAD_BAD_ALIGNMENT &&
        dma_calls == 0u);

    reset_fixture(PAYLOAD_BYTES);
    failures += expect("WINDOW_REJECT",
        c10_payload_load_file("C10/GRAPH74.BIN", 0x10000000u,
                              512u, crc) == C10_PAYLOAD_BAD_RANGE &&
        dma_calls == 0u);

    failures += expect("CACHED_DMA_REJECT",
        c10_payload_load_sd(PAYLOAD_LBA, 0x08000000u, 512u, 1000u) == C10_PAYLOAD_BAD_RANGE &&
        dma_calls == 0u);
    failures += expect("CACHED_CROSSING_REJECT",
        c10_payload_cpu_alias(0x07fffe00u, 1024u, NULL) == C10_PAYLOAD_BAD_RANGE);
    failures += expect("UNCACHED_BOUNDARY_ACCEPT",
        c10_payload_cpu_alias(0x07fffe00u, 512u, NULL) == C10_PAYLOAD_OK &&
        c10_payload_cpu_alias(0x0c000000u, 512u, NULL) == C10_PAYLOAD_OK);
    failures += expect("OVERFLOW_REJECT",
        c10_payload_cpu_alias(0xfffffe00u, 1024u, NULL) == C10_PAYLOAD_BAD_RANGE);

    {
        struct c10_payload_segment spans[] = {
            {512u, C10_PAYLOAD_DATA}, {1024u, C10_PAYLOAD_ZERO},
            {512u, C10_PAYLOAD_DATA}, {2048u, C10_PAYLOAD_ZERO}
        };
        uint8_t expected[4096] = {0};
        reset_fixture(1024u);
        memset(destination, 0xa5, 4096u);
        memcpy(expected, file_data, 512u);
        memcpy(expected + 1536u, file_data + 512u, 512u);
        crc = crc32_update(0xffffffffu, expected, sizeof expected) ^ 0xffffffffu;
        failures += expect("SEGMENT_DATA_ZERO_RECONSTRUCTION",
            c10_payload_load_segments("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                4096u, crc, spans, 4u) == C10_PAYLOAD_OK &&
            memcmp(destination, expected, 4096u) == 0 && dma_sectors == 2u);
        reset_fixture(1024u);
        spans[1].kind = C10_PAYLOAD_DATA;
        failures += expect("SEGMENT_WRONG_ZERO_KIND_CANNOT_PASS_CRC",
            c10_payload_load_segments("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                4096u, crc, spans, 4u) == C10_PAYLOAD_SIZE_ERROR && dma_calls == 0u);
        spans[1].kind = C10_PAYLOAD_ZERO;
        spans[1].bytes = 512u;
        failures += expect("SEGMENT_COVERAGE_REJECT_BEFORE_WRITE",
            c10_payload_load_segments("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                4096u, crc, spans, 4u) == C10_PAYLOAD_BAD_SEGMENTS && dma_calls == 0u);
        spans[1].bytes = 1023u;
        failures += expect("SEGMENT_ALIGNMENT_REJECT",
            c10_payload_load_segments("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                4096u, crc, spans, 4u) == C10_PAYLOAD_BAD_SEGMENTS);
        spans[1].bytes = 1024u;
        spans[1].kind = 2u;
        failures += expect("SEGMENT_INVALID_KIND_REJECT",
            c10_payload_load_segments("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                4096u, crc, spans, 4u) == C10_PAYLOAD_BAD_SEGMENTS);
        failures += expect("SEGMENT_NULL_REJECT",
            c10_payload_load_segments("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                4096u, crc, NULL, 1u) == C10_PAYLOAD_BAD_SEGMENTS);
        failures += expect("SEGMENT_COUNT_REJECT",
            c10_payload_load_segments("C10/GRAPH74.BIN", PAYLOAD_OFFSET,
                4096u, crc, spans, C10_PAYLOAD_MAX_SEGMENTS + 1u) == C10_PAYLOAD_BAD_SEGMENTS);
    }

    {
        const struct c10_payload_segment spans[] = {
            {512u, C10_PAYLOAD_DATA}, {1024u, C10_PAYLOAD_ZERO},
            {512u, C10_PAYLOAD_DATA}
        };
        uint8_t expected[2048] = {0};
        reset_fixture(PAYLOAD_BYTES);
        memcpy(expected, file_data + 512u, 512u);
        memcpy(expected + 1536u, file_data + 1024u, 512u);
        crc = crc32_update(~0u, expected, sizeof expected) ^ ~0u;
        memset(destination, 0xa5, 2560u);
        failures += expect("WINDOW_DATA_ZERO_ORIGINAL_ADDRESSES",
            c10_payload_load_segments_window("C10/GRAPH74.BIN", 512u, PAYLOAD_BYTES,
                PAYLOAD_OFFSET, 2048u, crc, spans, 3u) == C10_PAYLOAD_OK &&
            memcmp(destination, expected, 2048u) == 0 && destination[2048] == 0xa5 &&
            dma_first_lba == PAYLOAD_LBA + 1u && dma_sectors == 2u);
        reset_fixture(PAYLOAD_BYTES);
        failures += expect("WINDOW_CRC_REJECT",
            c10_payload_load_segments_window("C10/GRAPH74.BIN", 512u, PAYLOAD_BYTES,
                PAYLOAD_OFFSET, 2048u, crc ^ 1u, spans, 3u) == C10_PAYLOAD_CRC_ERROR);
        reset_fixture(PAYLOAD_BYTES);
        memset(destination, 0xa5, 2048u);
        seek_error = 1;
        failures += expect("WINDOW_SEEK_ERROR_BEFORE_WRITE",
            c10_payload_load_segments_window("C10/GRAPH74.BIN", 512u, PAYLOAD_BYTES,
                PAYLOAD_OFFSET, 2048u, crc, spans, 3u) == C10_PAYLOAD_FILE_ERROR &&
            dma_calls == 0u && close_calls == 1u && destination[0] == 0xa5);
        seek_error = 0; seek_short = 1;
        failures += expect("WINDOW_SEEK_SHORT_BEFORE_WRITE",
            c10_payload_load_segments_window("C10/GRAPH74.BIN", 512u, PAYLOAD_BYTES,
                PAYLOAD_OFFSET, 2048u, crc, spans, 3u) == C10_PAYLOAD_FILE_ERROR &&
            dma_calls == 0u && destination[0] == 0xa5);
        seek_short = 0;
        failures += expect("WINDOW_SOURCE_RANGE_REJECT",
            c10_payload_load_segments_window("C10/GRAPH74.BIN", PAYLOAD_BYTES - 512u,
                PAYLOAD_BYTES, PAYLOAD_OFFSET, 2048u, crc, spans, 3u) == C10_PAYLOAD_SIZE_ERROR &&
            dma_calls == 0u && destination[0] == 0xa5);
        failures += expect("WINDOW_SOURCE_OVERFLOW_REJECT",
            c10_payload_load_segments_window("C10/GRAPH74.BIN", 0xfffffe00u, 0xfffffe00u,
                PAYLOAD_OFFSET, 2048u, crc, spans, 3u) == C10_PAYLOAD_SIZE_ERROR && dma_calls == 0u);
        failures += expect("WINDOW_SOURCE_ALIGNMENT_REJECT",
            c10_payload_load_segments_window("C10/GRAPH74.BIN", 1u, PAYLOAD_BYTES,
                PAYLOAD_OFFSET, 2048u, crc, spans, 3u) == C10_PAYLOAD_BAD_ALIGNMENT && dma_calls == 0u);
        failures += expect("WINDOW_WHOLE_FILE_SIZE_REJECT",
            c10_payload_load_segments_window("C10/GRAPH74.BIN", 512u, PAYLOAD_BYTES - 512u,
                PAYLOAD_OFFSET, 2048u, crc, spans, 3u) == C10_PAYLOAD_SIZE_ERROR && dma_calls == 0u);
    }

    printf("PAYLOAD_DMA_SUMMARY calls=%u sectors=%u first_lba=0x%08x last_dst=0x%08x\n",
           dma_calls, dma_sectors, dma_first_lba, dma_last_destination);
    printf("C10_PAYLOAD_HOST_RESULT=%s\n", failures == 0 ? "PASS" : "FAIL");
    munmap(mapped, HOST_MAP_BYTES);
    return failures == 0 ? 0 : 1;
}
