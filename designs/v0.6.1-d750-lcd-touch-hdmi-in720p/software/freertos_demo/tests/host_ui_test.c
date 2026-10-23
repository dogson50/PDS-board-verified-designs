/* Runs production GUI/loader code with host-only MMIO/FatFs/RTOS adapters.
 * Checks behavior and file bounds; does not simulate the CPU, IRQ or panel. */
#define _CRT_SECURE_NO_WARNINGS
#define XINGSHU_HOST_TEST 1
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>
#include <direct.h>
#define REGION(name,type,count) static struct { uint8_t pre[32]; type data[count]; uint8_t post[32]; } name
REGION(host_font,uint8_t,283136);
REGION(host_frame,uint16_t,320*480);
REGION(host_wall,uint16_t,320*480);
REGION(host_splash,uint16_t,320*480);
REGION(host_icons,uint16_t,6*48*48);
REGION(host_canvas,uint8_t,224*156/8);
REGION(host_io,uint64_t,4096/8);
#define UI_FONT_ADDR ((uintptr_t)host_font.data)
#define UI_FRAME_ADDR ((uintptr_t)host_frame.data)
#define UI_WALL_ADDR ((uintptr_t)host_wall.data)
#define UI_SPLASH_ADDR ((uintptr_t)host_splash.data)
#define UI_ICONS_ADDR ((uintptr_t)host_icons.data)
#define UI_CANVAS_ADDR ((uintptr_t)host_canvas.data)
#define UI_STORAGE_ADDR ((uintptr_t)host_io.data)
#include "../app/storage_service.c"
#include "../app/xingshu_ui.c"
#include "../app/benchmark_service.c"

static TickType_t host_tick;
static unsigned host_flushes,host_notifies;
static char card_root[1024],output_root[1024];
static unsigned host_benchmark_failure,host_benchmark_calls;
static unsigned host_interactive_windows,host_leave_page;
static void tap(uint16_t x,uint16_t y);
static void snapshot(const char *name);
volatile uint32_t gt911_irq_count=17,gt911_irq_timeouts,gt911_irq_faults;
volatile uint32_t gt911_ready=1,gt911_io_errors;
TickType_t xTaskGetTickCount(void) { return host_tick; }
void vTaskDelay(TickType_t ticks) { host_tick+=ticks; }
TaskHandle_t xTaskGetCurrentTaskHandle(void) { return (void *)1; }
uint32_t ulTaskNotifyTake(BaseType_t clear,TickType_t ticks) { (void)clear; (void)ticks; return 0; }
void xTaskNotifyGive(TaskHandle_t handle) { assert(handle); ++host_notifies; }
void console_lock(void) { }
void console_unlock(void) { }
void console_putc(char c) { putchar(c); }
void console_puts(const char *s) { fputs(s,stdout); }
void console_puthex32(uint32_t value) { printf("%08x",value); }
uint32_t uxTaskGetStackHighWaterMark(TaskHandle_t h) { (void)h; return 1024u; }
int lcd_service_is_ready(void) { return 1; }
/* The host tests service/UI transitions with explicitly synthetic results.
 * CRC correctness and actual timing are verified separately on the CPU. */
void benchmark_core_run(uint32_t validation,benchmark_run_t *r)
{
    benchmark_status_t s;
    benchmark_snapshot(&s); assert(s.state==(validation?BENCH_VALIDATION:BENCH_PERFORMANCE));
    assert(!benchmark_request_run()); benchmark_uart_receive('c');
    /* Exercise the real touch mailbox, navigation and redraw while a timed
     * run is in progress; returning must preserve its state and identity. */
    xingshu_ui_step(); tap(260,460); assert(page==PAGE_HOME);
    tap(80,380); assert(page==PAGE_DIAG); host_tick+=1001u; xingshu_ui_step();
    snapshot(validation?"validation_interactive":"performance_interactive");
    tap(260,460); tap(230,380); assert(page==PAGE_SETTINGS);
    tap(260,460); tap(230,180); assert(page==PAGE_CPU);
    tap(100,410); assert(report.run_id==s.run_id && report.state==s.state);
    ++host_interactive_windows;
    if (validation && host_leave_page) { tap(260,460); tap(80,380); assert(page==PAGE_DIAG); }
    ++host_benchmark_calls; host_tick+=12000u;
    *r=(benchmark_run_t){0}; r->iterations=1500; r->cycles=2400000000ull; r->time_ms=12000;
    r->rate_milli=125000; r->per_mhz_milli=625;
    r->crc_ok=host_benchmark_failure!=(validation?2u:1u);
    r->seed_crc=(uint16_t)(validation?0x18f2:0xe9f5);
}
void lcd_service_flush(const uint16_t *p,uint16_t x0,uint16_t y0,uint16_t x1,uint16_t y1)
{ assert(p==UI_FRAME); assert(x0<=x1&&y0<=y1&&x1<320&&y1<480); ++host_flushes; }

static void disk_path(char *out,const char *relative)
{ int n=snprintf(out,1200,"%s/%s",card_root,relative); assert(n>0&&n<1200); }
FRESULT f_mount(FATFS *fs,const char *path,unsigned char now)
{ (void)path; (void)now; fs->mounted=GetFileAttributesA(card_root)!=INVALID_FILE_ATTRIBUTES; return fs->mounted?FR_OK:FR_DISK_ERR; }
FRESULT f_open(FIL *f,const char *path,unsigned char flags)
{
    char full[1200]; (void)flags; disk_path(full,path); f->fp=fopen(full,"rb");
    if (!f->fp) return FR_NO_FILE;
    fseek(f->fp,0,SEEK_END); f->bytes=(uint32_t)ftell(f->fp); rewind(f->fp); return FR_OK;
}
FRESULT f_close(FIL *f) { if (f->fp) fclose(f->fp); f->fp=NULL; return FR_OK; }
FRESULT f_read(FIL *f,void *b,UINT bytes,UINT *n)
{ *n=(UINT)fread(b,1,bytes,f->fp); return ferror(f->fp)?FR_DISK_ERR:FR_OK; }
FRESULT f_lseek(FIL *f,FSIZE_t offset) { return fseek(f->fp,(long)offset,SEEK_SET)==0?FR_OK:FR_DISK_ERR; }
char *f_gets(char *b,int n,FIL *f) { return fgets(b,n,f->fp); }
FRESULT f_opendir(DIR *d,const char *path)
{
    char full[1200],relative[128]; snprintf(relative,sizeof(relative),"%s/*",path); disk_path(full,relative);
    d->handle=FindFirstFileA(full,&d->entry); d->first=1;
    return d->handle==INVALID_HANDLE_VALUE?FR_NO_PATH:FR_OK;
}
FRESULT f_readdir(DIR *d,FILINFO *info)
{
    if (d->first) d->first=0;
    else if (!FindNextFileA(d->handle,&d->entry)) { info->fname[0]=0; return FR_OK; }
    strncpy(info->fname,d->entry.cFileName,12); info->fname[12]=0;
    info->fattrib=(d->entry.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)?AM_DIR:0; return FR_OK;
}
FRESULT f_closedir(DIR *d) { FindClose(d->handle); return FR_OK; }

static void snapshot(const char *name)
{
    char path[1200]; FILE *f; uint32_t i;
    snprintf(path,sizeof(path),"%s/%s.ppm",output_root,name); f=fopen(path,"wb"); assert(f);
    fprintf(f,"P6\n320 480\n255\n");
    for (i=0;i<UI_PIXELS;++i) {
        uint16_t c=UI_FRAME[i];
        fputc(((c>>11)&31)*255/31,f); fputc(((c>>5)&63)*255/63,f); fputc((c&31)*255/31,f);
    }
    fclose(f);
}
static void tap(uint16_t x,uint16_t y)
{ xingshu_touch_submit(x,y,1); xingshu_ui_step(); xingshu_touch_submit(0,0,0); xingshu_ui_step(); }
static void guard_bytes(const uint8_t *p) { unsigned i; for (i=0;i<32;++i) assert(p[i]==0xa5); }
#define CHECK_GUARD(r) do { guard_bytes(r.pre); guard_bytes(r.post); } while (0)
static void all_guards(void)
{
    CHECK_GUARD(host_font); CHECK_GUARD(host_frame); CHECK_GUARD(host_wall);
    CHECK_GUARD(host_splash); CHECK_GUARD(host_icons); CHECK_GUARD(host_canvas); CHECK_GUARD(host_io);
}
static void card_byte(const char *rel,long offset,int value)
{ char path[1200]; FILE *f; disk_path(path,rel); f=fopen(path,"r+b"); assert(f); fseek(f,offset,SEEK_SET); fputc(value,f); fclose(f); }
static uint8_t *read_card_file(const char *rel,size_t *size)
{
    char path[1200]; FILE *f; uint8_t *bytes;
    disk_path(path,rel); f=fopen(path,"rb"); assert(f); fseek(f,0,SEEK_END); *size=(size_t)ftell(f);
    bytes=malloc(*size); assert(bytes); rewind(f); assert(fread(bytes,1,*size,f)==*size); fclose(f); return bytes;
}
static void write_card_file(const char *rel,const uint8_t *bytes,size_t size)
{
    char path[1200]; FILE *f; disk_path(path,rel); f=fopen(path,"wb"); assert(f);
    assert(fwrite(bytes,1,size,f)==size); fclose(f);
}
int main(int argc,char **argv)
{
    uint32_t i,ink; uint16_t saved; int lenet=-1;
    size_t wall_size; uint8_t *wall_bytes,*top_bytes; uint16_t *wall_pixels;
    assert(argc==3); assert(sizeof(storage_context_t)<=4096);
    strncpy(card_root,argv[1],sizeof(card_root)-1); strncpy(output_root,argv[2],sizeof(output_root)-1);
    memset(&host_font,0xa5,sizeof(host_font)); memset(&host_frame,0xa5,sizeof(host_frame));
    memset(&host_wall,0xa5,sizeof(host_wall)); memset(&host_splash,0xa5,sizeof(host_splash));
    memset(&host_icons,0xa5,sizeof(host_icons)); memset(&host_canvas,0xa5,sizeof(host_canvas)); memset(&host_io,0xa5,sizeof(host_io));
    load_resources(); assert(storage_state==STORAGE_READY&&storage_assets==511u&&storage_model_count==2u);
    wall_bytes=read_card_file("SYSTEM/UI/WALL.BMP",&wall_size);
    wall_pixels=malloc(UI_PIXELS*2u); top_bytes=malloc(wall_size); assert(wall_pixels&&top_bytes);
    memcpy(wall_pixels,UI_WALL,UI_PIXELS*2u);
    { char path[1200]; FILE *f; snprintf(path,sizeof(path),"%s/wall.rgb565",output_root);
      f=fopen(path,"wb"); assert(f); assert(fwrite(UI_WALL,2,UI_PIXELS,f)==UI_PIXELS); fclose(f); }
    for (i=0;i<storage_model_count;++i) if (!strcmp(storage_models[i].id,"LENET5")) lenet=(int)i;
    assert(lenet>=0); assert(!strcmp(storage_models[lenet].name,"LeNet-5"));
    xingshu_ui_init(); snapshot("boot"); host_tick+=1201; xingshu_ui_step(); assert(page==PAGE_HOME); snapshot("home");
    tap(80,180); assert(page==PAGE_MODELS); tap(80,(uint16_t)(170+lenet*122)); assert(selected_model==lenet&&modal);
    tap(100,310); assert(!modal); snapshot("models"); tap(260,460); assert(page==PAGE_HOME);
    tap(230,180); assert(page==PAGE_CPU); tap(100,410); xingshu_ui_step();
    assert(report.state==BENCH_QUEUED&&!modal); snapshot("cpu_running");
    benchmark_service_step(); xingshu_ui_step();
    assert(report.state==BENCH_PASS&&report.performance.crc_ok&&report.validation.crc_ok&&host_benchmark_calls==2&&host_interactive_windows==2);
    snapshot("cpu_measure");
    /* A new request clears old scores immediately; busy requests never queue.
     * A CRC failure in either mode suppresses the combined PASS state. */
    host_benchmark_failure=2; tap(100,410); assert(report.state==BENCH_QUEUED&&!report.performance.rate_milli);
    benchmark_service_step(); xingshu_ui_step(); assert(report.state==BENCH_FAIL&&!report.validation.crc_ok);
    snapshot("cpu_failed");
    host_benchmark_failure=1; tap(100,410); benchmark_service_step(); xingshu_ui_step();
    assert(report.state==BENCH_FAIL&&!report.performance.crc_ok&&!report.validation.iterations);
    host_benchmark_failure=0; benchmark_uart_receive('c'); benchmark_service_step(); xingshu_ui_step();
    assert(report.state==BENCH_PASS&&report.run_id==4u&&host_benchmark_calls==7u);
    host_leave_page=1; benchmark_uart_receive('c'); benchmark_service_step(); xingshu_ui_step();
    assert(report.state==BENCH_PASS&&page==PAGE_DIAG&&report.run_id==5u); host_leave_page=0;
    tap(260,460);
    tap(80,280); assert(page==PAGE_VISION); tap(100,170); assert(draw_mode);
    xingshu_touch_submit(100,220,1); xingshu_ui_step(); xingshu_touch_submit(140,250,1); xingshu_ui_step();
    xingshu_touch_submit(0,0,0); xingshu_ui_step(); assert(canvas_has_ink); ink=0;
    for (i=0;i<UI_CANVAS_BYTES;++i) ink+=UI_CANVAS[i]!=0;
    assert(ink>30); saved=UI_FRAME[220*320+100];
    xingshu_touch_submit(170,260,1); xingshu_ui_step(); xingshu_touch_submit(180,290,1); xingshu_ui_step();
    xingshu_touch_submit(0,0,0); xingshu_ui_step(); assert(UI_FRAME[220*320+100]==saved);
    snapshot("handwriting"); tap(210,380); assert(modal); tap(100,310); assert(!modal&&UI_FRAME[220*320+100]==saved);
    tap(80,380); assert(!canvas_has_ink); tap(260,460); tap(230,280); assert(page==PAGE_RESULTS); snapshot("results");
    tap(260,460); tap(80,380); assert(page==PAGE_DIAG); host_tick+=1001; xingshu_ui_step(); snapshot("diagnostics");
    tap(260,460); tap(230,380); assert(page==PAGE_SETTINGS); snapshot("settings");
    /* Invalid coordinates and mailbox overflow cancel rather than click. */
    tap(0,20); assert(page==PAGE_SETTINGS); xingshu_touch_submit(65535,65535,1); xingshu_ui_step(); assert(!pressed);
    for (i=0;i<40;++i) xingshu_touch_submit(100,100,1);
    xingshu_ui_step(); assert(xingshu_touch_drops>0); xingshu_touch_submit(0,0,0); xingshu_ui_step(); assert(page==PAGE_SETTINGS);
    storage_waiter=(void *)1; tap(100,370); assert(storage_state==STORAGE_LOADING&&page==PAGE_BOOT&&host_notifies==1);
    load_resources(); host_tick+=1300; xingshu_ui_step(); host_tick+=1300; xingshu_ui_step(); assert(page==PAGE_HOME);
    /* Corrupt files: no region overrun, missing/corrupt resource is reported. */
    card_byte("SYSTEM/UI/WALL.BMP",18,0xff); load_resources(); assert(storage_state==STORAGE_ERROR&&!(storage_assets&ASSET_WALL));
    card_byte("SYSTEM/UI/WALL.BMP",18,0x40); load_resources(); assert(storage_state==STORAGE_READY);
    /* Independent file layouts: top-down rows, truncated header, huge offset. */
    memcpy(top_bytes,wall_bytes,wall_size);
    for (i=0;i<480u;++i) memcpy(top_bytes+54u+i*960u,wall_bytes+54u+(479u-i)*960u,960u);
    top_bytes[22]=0x20; top_bytes[23]=0xfe; top_bytes[24]=top_bytes[25]=0xff;
    write_card_file("SYSTEM/UI/WALL.BMP",top_bytes,wall_size);
    assert(load_bmp("SYSTEM/UI/WALL.BMP",UI_WALL,320,480)); assert(!memcmp(wall_pixels,UI_WALL,UI_PIXELS*2u));
    write_card_file("SYSTEM/UI/WALL.BMP",wall_bytes,53);
    assert(!load_bmp("SYSTEM/UI/WALL.BMP",UI_WALL,320,480)); assert(!memcmp(wall_pixels,UI_WALL,UI_PIXELS*2u));
    write_card_file("SYSTEM/UI/WALL.BMP",wall_bytes,wall_size);
    for (i=10;i<14;++i) card_byte("SYSTEM/UI/WALL.BMP",i,0xff);
    assert(!load_bmp("SYSTEM/UI/WALL.BMP",UI_WALL,320,480)); assert(!memcmp(wall_pixels,UI_WALL,UI_PIXELS*2u));
    write_card_file("SYSTEM/UI/WALL.BMP",wall_bytes,wall_size);
    free(top_bytes); free(wall_bytes); free(wall_pixels);
    card_byte("SYSTEM/FONTS/CHFONT.BIN",100,0xff); load_resources(); assert(storage_state==STORAGE_ERROR&&!(storage_assets&ASSET_FONT));
    storage_state=STORAGE_ERROR; navigate(PAGE_BOOT); xingshu_ui_step(); snapshot("resource_error");
    { char original[1024]; strcpy(original,card_root); strcat(card_root,"/not_present");
      load_resources(); assert(storage_state==STORAGE_ERROR&&!storage_assets); navigate(PAGE_BOOT);
      xingshu_ui_step(); snapshot("missing_card"); strcpy(card_root,original); }
    all_guards(); assert(host_flushes>20); printf("HOST_GUI_TEST_PASS flushes=%u\n",host_flushes); return 0;
}
