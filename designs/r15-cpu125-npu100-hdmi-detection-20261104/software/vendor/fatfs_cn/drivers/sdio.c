#include "sdio.h"

#include "soc.h"

static int sdio_wait_card(uint32_t timeout_polls)
{
    uint32_t poll;

    for (poll = 0u; poll < timeout_polls; ++poll) {
        if (sdio_card_status() == SDIO_CARD_WAIT) {
            return SDIO_OK;
        }
    }
    return SDIO_TIMEOUT;
}

uint32_t sdio_card_status(void)
{
    return SOC_SD_CARD_STAT;
}

uint32_t sdio_data_status(void)
{
    return SOC_SD_DATA_STAT;
}

uint32_t sdio_card_type(void)
{
    return SOC_SD_CARD_TYPE;
}

uint32_t sdio_status(void)
{
    return SOC_SD_STATUS;
}

int sdio_init(uint32_t timeout_polls)
{
    return sdio_wait_card(timeout_polls);
}

int sdio_wait_ready(uint32_t timeout_polls)
{
    uint32_t poll;

    for (poll = 0u; poll < timeout_polls; ++poll) {
        uint32_t status = SOC_SD_STATUS;
        if (status & SOC_SD_STATUS_ERROR) {
            return SDIO_ERROR;
        }
        if (status & SOC_SD_STATUS_WAIT) {
            return SDIO_OK;
        }
    }
    return SDIO_TIMEOUT;
}

int sdio_read(uint32_t lba, uint32_t sector_count, uint8_t *dst,
              uint32_t timeout_polls)
{
    uint32_t sectors_left = sector_count;
    uint32_t current_lba = lba;
    uint8_t *current_dst = (uint8_t *)dst;

    if (dst == (uint8_t *)0 || sector_count == 0u || sector_count > 255u) {
        return SDIO_BAD_PARAM;
    }

    /* The hardware FIFO holds 1024 words (eight sectors).  Read in chunks so
       a slow CPU or AXI peripheral cannot let a long card burst overflow it. */
    while (sectors_left != 0u) {
        uint32_t chunk = (sectors_left > 8u) ? 8u : sectors_left;
        uint32_t words_expected = chunk * 128u;
        uint32_t words_read = 0u;
        uint32_t idle_polls = 0u;
        int result = sdio_wait_ready(timeout_polls);

        if (result != SDIO_OK) {
            return result;
        }

        /* One 512-byte sector contains 128 words. */
        SOC_SD_CTRL = SOC_SD_CTRL_CLEAR_FIFO | SOC_SD_CTRL_CLEAR_STATUS;
        SOC_SD_LBA = current_lba;
        SOC_SD_COUNT = chunk;
        SOC_SD_CTRL = SOC_SD_CTRL_START;

        while (words_read < words_expected) {
            uint32_t status = SOC_SD_STATUS;
            uint32_t level;

            if (status & SOC_SD_STATUS_ERROR) {
                return SDIO_ERROR;
            }
            if (status & SOC_SD_STATUS_OVERFLOW) {
                return SDIO_OVERFLOW;
            }

            level = SOC_SD_FIFO_LEVEL;
            while (level != 0u && words_read < words_expected) {
                uint32_t word = SOC_SD_FIFO_DATA;
                uint32_t byte_index = words_read * 4u;
                current_dst[byte_index + 0u] = (uint8_t)(word >> 0);
                current_dst[byte_index + 1u] = (uint8_t)(word >> 8);
                current_dst[byte_index + 2u] = (uint8_t)(word >> 16);
                current_dst[byte_index + 3u] = (uint8_t)(word >> 24);
                ++words_read;
                --level;
                idle_polls = 0u;
            }

            if (++idle_polls >= timeout_polls) {
                return SDIO_TIMEOUT;
            }
        }

        current_lba += chunk;
        current_dst += chunk * 512u;
        sectors_left -= chunk;
    }

    return SDIO_OK;
}

int sdio_read_to_ddr(uint32_t lba, uint32_t sector_count,
                     uint32_t dst_addr, uint32_t timeout_polls)
{
    uint32_t sectors_left = sector_count;
    uint32_t current_lba = lba;
    uint32_t current_dst = dst_addr;
    uint32_t available_bytes;

    /* W2 consumes 32-bit words and the AXI writer converts the CPU-visible
       address to the local DDR address.  Reject an unaligned destination here
       rather than silently producing a byte-shifted image. */
    /* Use an inclusive byte count.  The previous `(available / 512) + 1`
       form accepted a destination in the final partial sector and allowed
       the last DMA beat to cross the shared-window limit. */
    available_bytes = (dst_addr <= SOC_CPU_SHARED_LIMIT_ADDR) ?
                      (SOC_CPU_SHARED_LIMIT_ADDR - dst_addr + 1u) : 0u;
    if (sector_count == 0u || sector_count > 255u ||
        (dst_addr & 3u) != 0u ||
        dst_addr < SOC_CPU_SHARED_BASE_ADDR ||
        dst_addr > SOC_CPU_SHARED_LIMIT_ADDR ||
        sector_count > (available_bytes / 512u)) {
        return SDIO_BAD_PARAM;
    }

    /* AXI2SD has a 1024-word FIFO and the native SD source has no ready
       signal.  Bound each hardware command to eight sectors (the FIFO's
       capacity) and advance the LBA/DDR destination between commands.  DDR
       drains considerably faster than SD, so this remains a streaming copy
       while preventing an oversized request from silently overflowing the
       packing FIFO. */
    while (sectors_left != 0u) {
        uint32_t chunk = (sectors_left > 8u) ? 8u : sectors_left;
        uint32_t poll;

        {
            int result = sdio_wait_ready(timeout_polls);
            if (result != SDIO_OK) {
                return result;
            }
        }

        SOC_SD_CTRL = SOC_SD_CTRL_CLEAR_FIFO | SOC_SD_CTRL_CLEAR_STATUS;
        SOC_SD_LBA = current_lba;
        SOC_SD_COUNT = chunk;
        SOC_SD_DMA_DEST = current_dst;
        SOC_SD_CTRL = SOC_SD_CTRL_DMA_START;

        for (poll = 0u; poll < timeout_polls; ++poll) {
            uint32_t status = SOC_SD_DMA_STATUS;
            if (status & SOC_SD_DMA_STATUS_ERROR) {
                return SDIO_ERROR;
            }
            if (status & SOC_SD_DMA_STATUS_DONE) {
                break;
            }
        }
        if (poll == timeout_polls) {
            return SDIO_TIMEOUT;
        }

        if (current_lba > UINT32_MAX - chunk ||
            chunk > ((SOC_CPU_SHARED_LIMIT_ADDR - current_dst + 1u) / 512u)) {
            return SDIO_BAD_PARAM;
        }
        current_lba += chunk;
        current_dst += chunk * 512u;
        sectors_left -= chunk;
    }

    return SDIO_OK;
}
