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
    C10_PAYLOAD_FILE_ERROR = -4,
    C10_PAYLOAD_SIZE_ERROR = -5,
    C10_PAYLOAD_CRC_ERROR = -6,
    C10_PAYLOAD_BAD_SEGMENTS = -7,
};

enum c10_payload_segment_kind { C10_PAYLOAD_DATA, C10_PAYLOAD_ZERO };
struct c10_payload_segment {
    uint32_t bytes;
    uint32_t kind;
};
#define C10_PAYLOAD_MAX_SEGMENTS UINT32_C(4096)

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

/* Load a dense, sector-aligned FAT file through the existing diskio/SD-DMA
 * path. The caller must have mounted FatFs and provide the expected CRC32 of
 * the file; no payload is accepted when size or CRC differs. */
int c10_payload_load_file(const char *path, uint32_t offset, uint32_t bytes,
                          uint32_t expected_crc32);

/* Trusted firmware manifest, consecutive destination spans covering exactly
 * bytes. DATA consumes the next compact-file sectors; ZERO writes actual
 * uncached DDR. CRC is read from all reconstructed DDR bytes, never inferred
 * from omitted file data. No arbitrary destination addresses come from SD. */
int c10_payload_load_segments(const char *path, uint32_t offset, uint32_t bytes,
                             uint32_t expected_crc32,
                             const struct c10_payload_segment *segments,
                             uint32_t segment_count);

/* Read a trusted segment window from a larger compact file. Validate the
 * exact whole-file size, source offset and DATA extent before writing DDR.
 * This permits weights and per-frame camera data to share MODEL.SEG without
 * copying compact bytes across logical ZERO gaps. It does not rearm C10. */
int c10_payload_load_segments_window(const char *path,
                             uint32_t file_offset, uint32_t file_total_bytes,
                             uint32_t offset, uint32_t bytes,
                             uint32_t expected_crc32,
                             const struct c10_payload_segment *segments,
                             uint32_t segment_count);

enum c10_payload_model_part {
    C10_PAYLOAD_WEIGHTS,
    C10_PAYLOAD_CAMERA,
    C10_PAYLOAD_SCRATCH
};

/* Fixed, generated model windows with independent physical DDR CRC checks.
 * Caller must own DDR and keep C10 idle; this does not drain or rearm it. */
int c10_payload_load_model_part(const char *path,
                                enum c10_payload_model_part part);

/* Validate the fixed feature/RGB/model address contract used by graph74. */
int c10_payload_self_check(void);

#endif /* D750_C10_PAYLOAD_H */
