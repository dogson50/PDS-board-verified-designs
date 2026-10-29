#ifndef D750_C10_PAYLOAD_H
#define D750_C10_PAYLOAD_H

#include <stdint.h>

#include "soc_address_map.h"

/* The SD controller accepts sector-aligned transfers. Keep each software
 * request within the verified eight-sector FIFO command size. */
#define C10_PAYLOAD_SECTOR_BYTES       UINT32_C(512)
#define C10_PAYLOAD_SECTORS_PER_CMD    UINT32_C(8)
#define C10_PAYLOAD_CMD_BYTES          (C10_PAYLOAD_SECTOR_BYTES * C10_PAYLOAD_SECTORS_PER_CMD)

enum c10_payload_result {
    C10_PAYLOAD_OK = 0,
    C10_PAYLOAD_BAD_RANGE = -1,
    C10_PAYLOAD_BAD_ALIGNMENT = -2,
    C10_PAYLOAD_BAD_LBA = -3,
};

/* Translate a C10 descriptor offset to the uncached CPU alias only after
 * checking alignment, overflow and the shared DDR window. */
int c10_payload_cpu_alias(uint32_t offset, uint32_t bytes,
                          uint32_t *cpu_addr_out);

/* Number of bounded SD DMA commands needed for a sector-aligned payload. */
uint32_t c10_payload_dma_commands(uint32_t bytes);

/* Load a sector-aligned payload into the uncached shared DDR alias. This is a
 * real SD->DDR operation when called on hardware; it does not manufacture a
 * hash or a Golden result. */
int c10_payload_load_sd(uint32_t lba, uint32_t offset, uint32_t bytes,
                        uint32_t timeout_polls);

/* Validate the fixed feature/RGB/model address contract used by graph74. */
int c10_payload_self_check(void);

#endif /* D750_C10_PAYLOAD_H */
