#ifndef D750_C10_PAYLOAD_HOST_FF_H
#define D750_C10_PAYLOAD_HOST_FF_H

#include <stdint.h>

typedef unsigned int UINT;
typedef uint32_t FSIZE_t;
typedef enum {
    FR_OK = 0,
    FR_NO_FILE = 4,
    FR_INVALID_OBJECT = 9,
    FR_DISK_ERR = 1
} FRESULT;

typedef struct {
    uint32_t position;
} FIL;

#define FA_READ 0x01u

FRESULT f_open(FIL *file, const char *path, uint8_t mode);
FSIZE_t f_size(const FIL *file);
FRESULT f_read(FIL *file, void *buffer, UINT bytes, UINT *read_bytes);
FRESULT f_lseek(FIL *file, FSIZE_t offset);
#define f_tell(file) ((file)->position)
FRESULT f_close(FIL *file);

#endif
