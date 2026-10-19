#ifndef HOST_FF_H
#define HOST_FF_H
#include <stdio.h>
#include <stdint.h>
#include <windows.h>
typedef unsigned int UINT;
typedef uint32_t FSIZE_t;
typedef int FRESULT;
typedef struct { int mounted; } FATFS;
typedef struct { FILE *fp; FSIZE_t bytes; } FIL;
typedef struct { HANDLE handle; WIN32_FIND_DATAA entry; int first; } DIR;
typedef struct { char fname[13]; uint8_t fattrib; } FILINFO;
#define FR_OK 0
#define FR_DISK_ERR 1
#define FR_NO_FILE 4
#define FR_NO_PATH 5
#define FA_READ 1
#define AM_DIR 16
#define f_size(f) ((f)->bytes)
FRESULT f_mount(FATFS *fs,const char *path,unsigned char now);
FRESULT f_open(FIL *file,const char *path,unsigned char flags);
FRESULT f_close(FIL *file);
FRESULT f_read(FIL *file,void *buffer,UINT bytes,UINT *read_bytes);
FRESULT f_lseek(FIL *file,FSIZE_t offset);
char *f_gets(char *buffer,int length,FIL *file);
FRESULT f_opendir(DIR *dir,const char *path);
FRESULT f_readdir(DIR *dir,FILINFO *info);
FRESULT f_closedir(DIR *dir);
#endif
