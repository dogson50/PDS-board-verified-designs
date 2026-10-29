#ifndef D750_C10_PAYLOAD_HOST_SDIO_H
#define D750_C10_PAYLOAD_HOST_SDIO_H

#include <stdint.h>

int sdio_read_to_ddr(uint32_t lba, uint32_t sector_count,
                     uint32_t dst_addr, uint32_t timeout_polls);

#endif
