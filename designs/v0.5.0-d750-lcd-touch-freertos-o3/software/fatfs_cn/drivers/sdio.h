#ifndef SOC_SDIO_H
#define SOC_SDIO_H

#include <stdint.h>

/* Software driver for the current AXI2SD read-only controller. */
enum sdio_result {
    SDIO_OK = 0,
    SDIO_ERROR = 1,
    SDIO_TIMEOUT = 2,
    SDIO_NOT_READY = 3,
    SDIO_BAD_PARAM = 4,
    SDIO_OVERFLOW = 5
};

/* Values exported by sd_sectors_high.card_stat. */
#define SDIO_CARD_WAIT       UINT32_C(11)
#define SDIO_CARD_UNKNOWN    UINT32_C(0)
#define SDIO_CARD_SD_V1      UINT32_C(1)
#define SDIO_CARD_SD_V2      UINT32_C(2)
#define SDIO_CARD_SDHC_V2    UINT32_C(3)

#define SDIO_DATA_TIMEOUT    UINT32_C(3)

/* Poll counts are deliberately explicit because this SoC has no timer yet. */
#define SDIO_INIT_TIMEOUT_POLLS UINT32_C(100000000)
#define SDIO_READ_TIMEOUT_POLLS UINT32_C(200000000)

uint32_t sdio_card_status(void);
uint32_t sdio_data_status(void);
uint32_t sdio_card_type(void);
uint32_t sdio_status(void);

int sdio_init(uint32_t timeout_polls);
int sdio_wait_ready(uint32_t timeout_polls);
int sdio_read(uint32_t lba, uint32_t sector_count, uint8_t *dst,
              uint32_t timeout_polls);

/* Start the hardware SD -> DDR W2 path.  dst_addr is a CPU-visible DDR
   address (normally 0x9000_0000 or another address in the 0x8... window).
   The transfer is completed by DMA4DDR_ctrl_v1; the CPU only polls status. */
int sdio_read_to_ddr(uint32_t lba, uint32_t sector_count,
                     uint32_t dst_addr, uint32_t timeout_polls);

#endif
