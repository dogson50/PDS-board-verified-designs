#include <stdint.h>
#include "ff.h"
#include "sd_model.h"
#include "model_identity.h"

#define MODEL_PATH "SYSTEM/MODELS/YOLOV8N/"
typedef struct { uint32_t offset, destination, bytes, crc; } extent_t;
static uint8_t verify_buffer[4096];
static FIL model_file, map_file;
static uint32_t word(const uint8_t *p)
{
    return (uint32_t)p[0] | (uint32_t)p[1] << 8 |
           (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}
static uint32_t crc_update(uint32_t crc, const uint8_t *p, uint32_t n)
{
    while (n--) {
        crc ^= *p++;
        for (unsigned bit=0; bit<8; ++bit)
            crc=(crc>>1)^(0xedb88320u & (0u-(crc&1u)));
    }
    return crc;
}
static int read_exact(FIL *file,void *buffer, uint32_t bytes)
{
    UINT got=0;
    return f_read(file,buffer,bytes,&got)==FR_OK && got==bytes;
}
static int read_extent(extent_t *e,uint32_t *table_crc,uint32_t *next_offset,uint32_t *last_end)
{
    uint8_t record[16];
    if (!read_exact(&map_file,record,16)) return 0;
    *table_crc=crc_update(*table_crc,record,16);
    e->offset=word(record); e->destination=word(record+4);
    e->bytes=word(record+8); e->crc=word(record+12);
    if (e->offset!=*next_offset || !e->bytes ||
        ((e->offset|e->destination|e->bytes)&511u) ||
        e->offset>MODEL_DATA_BYTES || e->bytes>MODEL_DATA_BYTES-e->offset ||
        e->destination<0x94000000u || e->destination>=0x96e00000u ||
        e->bytes>0x96e00000u-e->destination || e->destination<*last_end) return 0;
    *next_offset+=e->bytes; *last_end=e->destination+e->bytes;
    return 1;
}
int sd_model_load(uint32_t *loaded_bytes)
{
    static const uint8_t magic[8]={'R','1','5','W','G','T','1',0};
    uint8_t header[32];
    extent_t e;
    uint32_t table_crc=0xffffffffu, all_crc=0xffffffffu, next_offset=0, last_end=0;
    int result=1;
    *loaded_bytes=0;
    int data_open=0;
    if (f_open(&map_file,MODEL_PATH "WEIGHTS.MAP",FA_READ)!=FR_OK) return 1;
    if (f_size(&map_file)!=32u+MODEL_EXTENTS*16u || !read_exact(&map_file,header,32)) goto close;
    for (unsigned i=0;i<8;++i) if (header[i]!=magic[i]) goto close;
    if (word(header+8)!=1 || word(header+12)!=MODEL_EXTENTS || MODEL_EXTENTS>8192u ||
        word(header+16)!=MODEL_DATA_BYTES || word(header+20)!=MODEL_DATA_CRC32 ||
        word(header+24)!=MODEL_RECORD_CRC32 || word(header+28)) goto close;
    for (unsigned i=0;i<MODEL_EXTENTS;++i) {
        if (!read_extent(&e,&table_crc,&next_offset,&last_end)) goto close;
    }
    if (~table_crc!=MODEL_RECORD_CRC32 || next_offset!=MODEL_DATA_BYTES) goto close;
    if (f_lseek(&map_file,32)!=FR_OK) goto close;
    if (f_open(&model_file,MODEL_PATH "WEIGHTS.BIN",FA_READ)!=FR_OK) goto close;
    data_open=1;
    result=2;
    if (f_size(&model_file)!=MODEL_DATA_BYTES) goto close;
    /* Verify every source sector before issuing any write into NPU DDR. */
    table_crc=0xffffffffu; next_offset=0; last_end=0;
    for (unsigned i=0;i<MODEL_EXTENTS;++i) {
        if (!read_extent(&e,&table_crc,&next_offset,&last_end)) goto close;
        uint32_t left=e.bytes, crc=0xffffffffu;
        while (left) {
            uint32_t n=left>sizeof(verify_buffer)?sizeof(verify_buffer):left;
            if (!read_exact(&model_file,verify_buffer,n)) goto close;
            crc=crc_update(crc,verify_buffer,n);
            all_crc=crc_update(all_crc,verify_buffer,n); left-=n;
            sd_model_progress(e.offset+e.bytes-left,MODEL_DATA_BYTES);
        }
        if (~crc!=e.crc) goto close;
    }
    if (~all_crc!=MODEL_DATA_CRC32 || ~table_crc!=MODEL_RECORD_CRC32 ||
        f_lseek(&model_file,0)!=FR_OK || f_lseek(&map_file,32)!=FR_OK) goto close;
    result=3;
    /* Full-sector aligned f_read takes diskio's shared-DDR DMA branch.
       Never dereference this destination: CPU PMA deliberately rejects it. */
    table_crc=0xffffffffu; next_offset=0; last_end=0;
    for (unsigned i=0;i<MODEL_EXTENTS;++i) {
        if (!read_extent(&e,&table_crc,&next_offset,&last_end)) goto close;
        uint32_t done=0;
        while (done<e.bytes) {
            uint32_t n=e.bytes-done;
            if (n>4096u) n=4096u;
            if ((f_tell(&model_file)&511u) ||
                !read_exact(&model_file,(void *)(uintptr_t)(e.destination+done),n)) goto close;
            done+=n; *loaded_bytes+=n;
            sd_model_progress(*loaded_bytes,MODEL_DATA_BYTES);
        }
    }
    if (~table_crc!=MODEL_RECORD_CRC32) goto close;
    result=0;
close:
    if (data_open) (void)f_close(&model_file);
    (void)f_close(&map_file);
    return result;
}
