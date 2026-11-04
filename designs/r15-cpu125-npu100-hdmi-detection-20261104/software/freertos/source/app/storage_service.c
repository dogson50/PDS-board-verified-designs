#include <stdint.h>
#include "FreeRTOS.h"
#include "task.h"
#include "console.h"
#include "storage_service.h"
#include "ui_memory.h"
#include "ff.h"
#include "npu_service.h"
#include "sd_model.h"

volatile uint32_t storage_state = STORAGE_LOADING;
volatile uint32_t storage_assets, storage_last_error, storage_model_count;
ui_model_t storage_models[UI_MAX_MODELS];
/* All FatFs access belongs to this task. Persistent objects survive reload. */
typedef struct {
    FATFS fs;
    FIL file;
    DIR dir;
    uint8_t row[UI_WIDTH * 3u];
} storage_context_t;
_Static_assert(sizeof(storage_context_t)<=4096u,"storage workspace exceeds reserved DDR page");
/* CPU-owned cacheable DDR workspace; diskio uses CPU/FIFO reads here. */
#define storage_context ((storage_context_t *)(uintptr_t)UI_STORAGE_ADDR)
#define storage_fs (storage_context->fs)
#define storage_file (storage_context->file)
#define storage_dir (storage_context->dir)
#define bmp_row (storage_context->row)
static TaskHandle_t storage_waiter;

static uint32_t little32(const uint8_t *p)
{
    return (uint32_t)p[0] | ((uint32_t)p[1]<<8) | ((uint32_t)p[2]<<16) | ((uint32_t)p[3]<<24);
}
static int equal_text(const char *a, const char *b)
{
    while (*a && *a==*b) { ++a; ++b; }
    return *a==*b;
}
static void copy_value(char *dst, const char *src, uint32_t capacity)
{
    uint32_t n=0;
    while (n+1u<capacity && src[n] && src[n]!='\r' && src[n]!='\n') {
        dst[n]=((uint8_t)src[n]>=32u && (uint8_t)src[n]<127u)?src[n]:'?'; ++n;
    }
    dst[n]=0;
}
static int read_exact(void *dst, UINT bytes)
{
    UINT n=0;
    return f_read(&storage_file,dst,bytes,&n)==FR_OK && n==bytes;
}
static void resource_error(uint32_t code)
{
    storage_last_error=code;
    console_lock(); console_puts("STORAGE_ERROR=0x"); console_puthex32(code);
    console_puts("\r\n"); console_unlock();
}
static int load_font(void)
{
    uint8_t *font=(uint8_t *)(uintptr_t)UI_FONT_ADDR;
    uint32_t crc=UINT32_C(0xffffffff),i,bit;
    FRESULT r=f_open(&storage_file,"SYSTEM/FONTS/CHFONT.BIN",FA_READ);
    if (r==FR_NO_FILE || r==FR_NO_PATH) r=f_open(&storage_file,"CHFONT.BIN",FA_READ);
    if (r!=FR_OK) return 0;
    if (f_size(&storage_file)!=UI_FONT_BYTES || !read_exact(font,UI_FONT_BYTES)) {
        (void)f_close(&storage_file); return 0;
    }
    (void)f_close(&storage_file);
    if (font[0]!='Z'||font[1]!='J'||font[2]!='Y'||font[3]!='G'||font[4]!='B'||
        font[5]!='K'||font[6]!='1'||font[7]!='6'||font[8]!=1||font[9]!=16||font[10]!=16||font[11]!=1||
        little32(font+20)!=64u||little32(font+24)!=282816u) return 0;
    for (i=64u;i<282816u;++i) {
        crc^=font[i];
        for (bit=0;bit<8u;++bit) crc=(crc>>1)^((0u-(crc&1u))&UINT32_C(0xedb88320));
    }
    if ((crc^UINT32_C(0xffffffff))!=little32(font+28)) return 0;
    console_lock(); console_puts("CHFONT_LOAD_OK BYTES=00045200 HEADER_OK CRC_OK\r\n"); console_unlock();
    return 1;
}
/* Fixed size, format, stride and file bounds checked before DDR writes. */
static int load_bmp(const char *path,uint16_t *dst,uint32_t width,uint32_t height)
{
    uint8_t h[54];
    uint32_t offset,stride,y,x,top_down,actual_height,file_bytes;
    if (f_open(&storage_file,path,FA_READ)!=FR_OK) return 0;
    file_bytes=(uint32_t)f_size(&storage_file);
    if (!read_exact(h,sizeof(h))) goto bad;
    offset=little32(h+10); actual_height=little32(h+22); top_down=actual_height>>31;
    if (top_down) actual_height=0u-actual_height;
    stride=(width*3u+3u)&~3u;
    if (h[0]!='B'||h[1]!='M'||little32(h+2)!=file_bytes||little32(h+14)!=40u||
        little32(h+18)!=width||actual_height!=height||h[26]!=1||h[27]!=0||h[28]!=24||h[29]!=0||
        little32(h+30)!=0||offset<54u||offset>file_bytes||width>UI_WIDTH||
        stride>sizeof(bmp_row)||stride*height>file_bytes-offset) goto bad;
    if (f_lseek(&storage_file,offset)!=FR_OK) goto bad;
    for (y=0;y<height;++y) {
        uint16_t *row=dst+(top_down?y:height-1u-y)*width;
        if (!read_exact(bmp_row,stride)) goto bad;
        for (x=0;x<width;++x) {
            uint8_t *b=bmp_row+x*3u;
            row[x]=(uint16_t)(((uint16_t)(b[2]&0xf8u)<<8)|((uint16_t)(b[1]&0xfcu)<<3)|(b[0]>>3));
        }
        if ((y&15u)==15u) vTaskDelay(pdMS_TO_TICKS(1u));
    }
    (void)f_close(&storage_file); return 1;
bad:
    (void)f_close(&storage_file); return 0;
}
static void scan_models(void)
{
    FILINFO info;
    uint32_t n=0,i,j;
    char path[48],line[96];
    if (f_opendir(&storage_dir,"SYSTEM/MODELS")!=FR_OK) return;
    while (n<UI_MAX_MODELS && f_readdir(&storage_dir,&info)==FR_OK && info.fname[0]) {
        ui_model_t *m=&storage_models[n];
        if (!(info.fattrib&AM_DIR)||info.fname[0]=='.') continue;
        copy_value(m->id,info.fname,sizeof(m->id)); copy_value(m->name,info.fname,sizeof(m->name));
        m->declared_installed=0;
        copy_value(path,"SYSTEM/MODELS/",sizeof(path)); i=14u;
        for (j=0;m->id[j] && i<sizeof(path)-12u;++j) path[i++]=m->id[j];
        copy_value(path+i,"/MODEL.INI",sizeof(path)-i);
        if (f_open(&storage_file,path,FA_READ)!=FR_OK) continue;
        while (f_gets(line,sizeof(line),&storage_file)) {
            if (line[0]=='n'&&line[1]=='a'&&line[2]=='m'&&line[3]=='e'&&line[4]=='=')
                copy_value(m->name,line+5,sizeof(m->name));
            if (equal_text(line,"installed=1\n")||equal_text(line,"installed=1\r\n")) m->declared_installed=1;
        }
        (void)f_close(&storage_file); ++n;
    }
    (void)f_closedir(&storage_dir); storage_model_count=n;
}
static void load_resources(void)
{
    static const char *const paths[6]={"SYSTEM/ICONS/MODEL.BMP","SYSTEM/ICONS/CPU.BMP",
        "SYSTEM/ICONS/VISION.BMP","SYSTEM/ICONS/RESULT.BMP","SYSTEM/ICONS/DIAG.BMP","SYSTEM/ICONS/SETTING.BMP"};
    uint32_t flags=0,i; char version[96]; int version_ok=0; FRESULT version_result;
    uint32_t model_bytes=0,model_error=0x200u;
    uint64_t model_begin=npu_cpu_cycles();
    if (!npu_storage_begin()) return;
    storage_state=STORAGE_LOADING; storage_assets=0; storage_model_count=0; storage_last_error=0;
    for (i=0;i<sizeof(storage_context_t);++i) ((uint8_t *)storage_context)[i]=0;
    if (f_mount(&storage_fs,"",1u)!=FR_OK) { resource_error(0x100u); goto done; }
    console_lock(); console_puts("FAT_MOUNT_OK\r\n"); console_unlock();
    if (load_font()) flags|=ASSET_FONT; else resource_error(0x500u);
    version_result=f_open(&storage_file,"SYSTEM/VERSION.TXT",FA_READ);
    console_lock(); console_puts("SYSTEM_VERSION_OPEN="); console_puthex32((uint32_t)version_result);
    console_puts("\r\n"); console_unlock();
    if (version_result==FR_OK) {
        while (f_gets(version,sizeof(version),&storage_file)) {
            console_lock(); console_puts("SYSTEM_VERSION_LINE="); console_puts(version);
            console_puts("\r\n"); console_unlock();
            if (equal_text(version,"RESOURCE_VERSION=2\n")||equal_text(version,"RESOURCE_VERSION=2\r\n")) version_ok=1;
        }
        (void)f_close(&storage_file);
    }
    if (!version_ok) { resource_error(0x600u); goto done; }
    if (load_bmp("SYSTEM/UI/WALL.BMP",UI_WALL,UI_WIDTH,UI_HEIGHT)) flags|=ASSET_WALL;
    else resource_error(0x601u);
    if (load_bmp("SYSTEM/BOOT/SPLASH.BMP",UI_SPLASH,UI_WIDTH,UI_HEIGHT)) flags|=ASSET_SPLASH;
    else resource_error(0x602u);
    for (i=0;i<6u;++i) {
        if (load_bmp(paths[i],UI_ICONS+i*UI_ICON_PIXELS,48u,48u)) flags|=ASSET_ICON(i);
        else resource_error(0x610u+i);
    }
    scan_models();
    model_begin=npu_cpu_cycles();
    model_error=(uint32_t)sd_model_load(&model_bytes);
    console_lock(); console_puts(model_error?"NPU_SD_LOAD_FAILED code=":"NPU_SD_LOAD_OK bytes=");
    console_puthex32(model_error?model_error:model_bytes); console_puts("\r\n"); console_unlock();
done:
    npu_storage_complete(model_error,model_bytes,npu_cpu_cycles()-model_begin);
#ifndef XINGSHU_HOST_TEST
    __asm__ volatile ("fence rw,rw" ::: "memory");
#endif
    taskENTER_CRITICAL(); storage_assets=flags;
    storage_state=storage_last_error?STORAGE_ERROR:STORAGE_READY; taskEXIT_CRITICAL();
    console_lock(); console_puts("XINGSHU_RESOURCES flags="); console_puthex32(flags);
    console_puts(" models="); console_puthex32(storage_model_count);
    console_puts(" state="); console_puthex32(storage_state); console_puts("\r\n"); console_unlock();
}
void storage_request_reload(void)
{
    taskENTER_CRITICAL();
    if (storage_waiter && storage_state!=STORAGE_LOADING && !npu_is_active()) {
        storage_state=STORAGE_LOADING; storage_assets=0; xTaskNotifyGive(storage_waiter);
    }
    taskEXIT_CRITICAL();
}
void storage_service_task(void *argument)
{
    (void)argument; storage_waiter=xTaskGetCurrentTaskHandle();
    console_lock(); console_puts("STORAGE_TASK_START\r\n"); console_unlock();
    for (;;) { load_resources(); (void)ulTaskNotifyTake(pdTRUE,portMAX_DELAY); }
}
#ifdef XINGSHU_HOST_TEST
void storage_host_load(void) { load_resources(); }
#endif
