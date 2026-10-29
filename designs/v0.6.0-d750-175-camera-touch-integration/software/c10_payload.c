#include "c10_payload.h"

#include "sdio.h"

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
        __asm__ volatile("fence iorw, iorw" ::: "memory");
        result = sdio_read_to_ddr(current_lba, chunk, current_cpu,
                                  timeout_polls);
        __asm__ volatile("fence iorw, iorw" ::: "memory");
        if (result != 0) {
            return result;
        }
        current_lba += chunk;
        current_cpu += chunk * C10_PAYLOAD_SECTOR_BYTES;
        sectors_left -= chunk;
    }
    return C10_PAYLOAD_OK;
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
