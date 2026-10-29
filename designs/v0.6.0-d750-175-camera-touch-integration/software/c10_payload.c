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
    FIL file;
    uint32_t cpu_addr;
    uint32_t remaining;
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
    open_result = f_open(&file, path, FA_READ);
    if (open_result != FR_OK) {
        return C10_PAYLOAD_FILE_ERROR;
    }
    if ((uint64_t)f_size(&file) != (uint64_t)bytes) {
        (void)f_close(&file);
        return C10_PAYLOAD_SIZE_ERROR;
    }

    remaining = bytes;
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
        crc = c10_crc32_update(crc, (const uint8_t *)(uintptr_t)cpu_addr,
                               (uint32_t)received);
        cpu_addr += (uint32_t)received;
        remaining -= (uint32_t)received;
    }
    (void)f_close(&file);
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
