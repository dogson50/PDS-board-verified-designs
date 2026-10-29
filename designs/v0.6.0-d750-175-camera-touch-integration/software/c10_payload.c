#include "c10_payload.h"

#include "ff.h"
#include "sdio.h"

#ifdef C10_PAYLOAD_HOST_TEST
#define C10_PAYLOAD_FENCE() __asm__ volatile("" ::: "memory")
#else
#define C10_PAYLOAD_FENCE() __asm__ volatile("fence iorw, iorw" ::: "memory")
#endif

static uint32_t c10_crc32_update(uint32_t crc, const uint8_t *data,
                                 uint32_t bytes)
{
    uint32_t index;
    for (index = 0u; index < bytes; ++index) {
        uint32_t bit;
        crc ^= data[index];
        for (bit = 0u; bit < 8u; ++bit) {
            crc = (crc >> 1) ^ ((0u - (crc & 1u)) & UINT32_C(0xedb88320));
        }
    }
    return crc;
}

static int c10_payload_range_valid(uint32_t offset, uint32_t bytes)
{
    uint64_t end = (uint64_t)offset + (uint64_t)bytes;
    return bytes != 0u && end <= UINT32_C(0x10000000);
}

int c10_payload_cpu_alias(uint32_t offset, uint32_t bytes,
                          uint32_t *cpu_addr_out)
{
    uint64_t cpu_end;

    if ((offset % C10_PAYLOAD_SECTOR_BYTES) != 0u ||
        (bytes % C10_PAYLOAD_SECTOR_BYTES) != 0u) {
        return C10_PAYLOAD_BAD_ALIGNMENT;
    }
    if (!c10_payload_range_valid(offset, bytes)) {
        return C10_PAYLOAD_BAD_RANGE;
    }

    cpu_end = (uint64_t)SOC_C10_CPU_ALIAS_BASE + (uint64_t)offset + bytes;
    if (cpu_end > (uint64_t)SOC_CPU_SHARED_LIMIT_ADDR + 1u) {
        return C10_PAYLOAD_BAD_RANGE;
    }
    /* This loader has no cache maintenance API. A fence orders MMIO but
       cannot make a DMA write coherent with the explicit cached window. */
    if ((uint64_t)SOC_C10_CPU_ALIAS_BASE + offset <= SOC_DMA_CACHED_LIMIT_ADDR &&
        cpu_end > SOC_DMA_CACHED_BASE_ADDR) {
        return C10_PAYLOAD_BAD_RANGE;
    }
    if (cpu_addr_out != (uint32_t *)0) {
        *cpu_addr_out = SOC_C10_CPU_ALIAS_BASE + offset;
    }
    return C10_PAYLOAD_OK;
}

uint32_t c10_payload_dma_commands(uint32_t bytes)
{
    uint32_t sectors;
    if (bytes == 0u || (bytes % C10_PAYLOAD_SECTOR_BYTES) != 0u) {
        return 0u;
    }
    sectors = bytes / C10_PAYLOAD_SECTOR_BYTES;
    return (sectors + C10_PAYLOAD_SECTORS_PER_CMD - 1u) /
           C10_PAYLOAD_SECTORS_PER_CMD;
}

int c10_payload_load_sd(uint32_t lba, uint32_t offset, uint32_t bytes,
                        uint32_t timeout_polls)
{
    uint32_t cpu_addr;
    uint32_t sectors_left;
    uint32_t current_lba = lba;
    uint32_t current_cpu;
    int result = c10_payload_cpu_alias(offset, bytes, &cpu_addr);

    if (result != C10_PAYLOAD_OK) {
        return result;
    }
    if (timeout_polls == 0u) {
        return C10_PAYLOAD_BAD_RANGE;
    }
    sectors_left = bytes / C10_PAYLOAD_SECTOR_BYTES;
    current_cpu = cpu_addr;
    while (sectors_left != 0u) {
        uint32_t chunk = sectors_left > C10_PAYLOAD_SECTORS_PER_CMD ?
                         C10_PAYLOAD_SECTORS_PER_CMD : sectors_left;

        if (current_lba > UINT32_MAX - chunk) {
            return C10_PAYLOAD_BAD_LBA;
        }
        C10_PAYLOAD_FENCE();
        result = sdio_read_to_ddr(current_lba, chunk, current_cpu,
                                  timeout_polls);
        C10_PAYLOAD_FENCE();
        if (result != 0) {
            return result;
        }
        current_lba += chunk;
        current_cpu += chunk * C10_PAYLOAD_SECTOR_BYTES;
        sectors_left -= chunk;
    }
    return C10_PAYLOAD_OK;
}

int c10_payload_load_file(const char *path, uint32_t offset, uint32_t bytes,
                          uint32_t expected_crc32)
{
    const struct c10_payload_segment segment = {bytes, C10_PAYLOAD_DATA};
    return c10_payload_load_segments(path, offset, bytes, expected_crc32,
                                     &segment, 1u);
}

int c10_payload_load_segments(const char *path, uint32_t offset, uint32_t bytes,
                             uint32_t expected_crc32,
                             const struct c10_payload_segment *segments,
                             uint32_t segment_count)
{
    FIL file;
    uint32_t cpu_addr;
    uint32_t first_cpu;
    uint64_t logical_bytes = 0u;
    uint64_t file_bytes = 0u;
    uint32_t crc = UINT32_C(0xffffffff);
    FRESULT open_result;
    int address_result;

    if (path == (const char *)0 || bytes == 0u) {
        return C10_PAYLOAD_BAD_RANGE;
    }
    address_result = c10_payload_cpu_alias(offset, bytes, &cpu_addr);
    if (address_result != C10_PAYLOAD_OK) {
        return address_result;
    }
    if (segments == (const struct c10_payload_segment *)0 ||
        segment_count == 0u || segment_count > C10_PAYLOAD_MAX_SEGMENTS) {
        return C10_PAYLOAD_BAD_SEGMENTS;
    }
    /* Validate the complete manifest before any destination is touched. */
    for (uint32_t i = 0u; i < segment_count; ++i) {
        if (segments[i].bytes == 0u ||
            segments[i].bytes % C10_PAYLOAD_SECTOR_BYTES != 0u ||
            segments[i].kind > C10_PAYLOAD_ZERO) {
            return C10_PAYLOAD_BAD_SEGMENTS;
        }
        logical_bytes += segments[i].bytes;
        if (segments[i].kind == C10_PAYLOAD_DATA)
            file_bytes += segments[i].bytes;
    }
    if (logical_bytes != bytes || file_bytes > UINT32_MAX) {
        return C10_PAYLOAD_BAD_SEGMENTS;
    }
    open_result = f_open(&file, path, FA_READ);
    if (open_result != FR_OK) {
        return C10_PAYLOAD_FILE_ERROR;
    }
    if ((uint64_t)f_size(&file) != file_bytes) {
        (void)f_close(&file);
        return C10_PAYLOAD_SIZE_ERROR;
    }

    first_cpu = cpu_addr;
    for (uint32_t i = 0u; i < segment_count; ++i) {
      uint32_t remaining = segments[i].bytes;
      if (segments[i].kind == C10_PAYLOAD_ZERO) {
        volatile uint32_t *destination = (volatile uint32_t *)(uintptr_t)cpu_addr;
        for (uint32_t word = 0u; word < remaining / 4u; ++word)
            destination[word] = 0u;
        cpu_addr += remaining;
        continue;
      }
      while (remaining != 0u) {
        UINT request = (UINT)(remaining > C10_PAYLOAD_CMD_BYTES ?
                              C10_PAYLOAD_CMD_BYTES : remaining);
        UINT received = 0u;
        FRESULT read_result;

        /* request is sector aligned and the destination is in the uncached
         * shared window, so diskio can select the verified SD->DDR DMA path. */
        C10_PAYLOAD_FENCE();
        read_result = f_read(&file, (void *)(uintptr_t)cpu_addr,
                             request, &received);
        C10_PAYLOAD_FENCE();
        if (read_result != FR_OK || received != request) {
            (void)f_close(&file);
            return C10_PAYLOAD_FILE_ERROR;
        }
        cpu_addr += (uint32_t)received;
        remaining -= (uint32_t)received;
      }
    }
    (void)f_close(&file);
    C10_PAYLOAD_FENCE();
    /* Real readback covers ZERO too. The uncached range check above is
     * necessary: a memory fence alone cannot repair a cached DMA alias. */
    crc = c10_crc32_update(crc, (const uint8_t *)(uintptr_t)first_cpu, bytes);
    return (crc ^ UINT32_C(0xffffffff)) == expected_crc32 ?
           C10_PAYLOAD_OK : C10_PAYLOAD_CRC_ERROR;
}

int c10_payload_self_check(void)
{
    uint32_t cpu_addr;
    if (c10_payload_cpu_alias(SOC_C10_FEATURE_OFFSET,
                              SOC_C10_FEATURE_BYTES, &cpu_addr) != C10_PAYLOAD_OK ||
        cpu_addr != SOC_C10_CPU_ALIAS_BASE + SOC_C10_FEATURE_OFFSET) {
        return C10_PAYLOAD_BAD_RANGE;
    }
    if (c10_payload_cpu_alias(SOC_C10_RGB_OFFSET,
                              SOC_C10_RGB_BYTES, &cpu_addr) != C10_PAYLOAD_OK ||
        cpu_addr != SOC_C10_CPU_ALIAS_BASE + SOC_C10_RGB_OFFSET) {
        return C10_PAYLOAD_BAD_RANGE;
    }
    if (c10_payload_cpu_alias(SOC_C10_MODEL_OFFSET,
                              SOC_C10_MODEL_END_OFFSET - SOC_C10_MODEL_OFFSET,
                              &cpu_addr) != C10_PAYLOAD_OK ||
        cpu_addr != SOC_C10_CPU_ALIAS_BASE + SOC_C10_MODEL_OFFSET) {
        return C10_PAYLOAD_BAD_RANGE;
    }
    return C10_PAYLOAD_OK;
}
