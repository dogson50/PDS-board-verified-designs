#define XINGSHU_HOST_TEST 1
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define REGION(name,type,count) static struct { uint8_t pre[32]; type data[count]; uint8_t post[32]; } name
REGION(host_font,uint8_t,283136);
REGION(host_frame,uint16_t,320*480);
REGION(host_wall,uint16_t,320*480);
REGION(host_splash,uint16_t,320*480);
REGION(host_icons,uint16_t,6*48*48);
REGION(host_canvas,uint8_t,224*156/8);
#define UI_FONT_ADDR ((uintptr_t)host_font.data)
#define UI_FRAME_ADDR ((uintptr_t)host_frame.data)
#define UI_WALL_ADDR ((uintptr_t)host_wall.data)
#define UI_SPLASH_ADDR ((uintptr_t)host_splash.data)
#define UI_ICONS_ADDR ((uintptr_t)host_icons.data)
#define UI_CANVAS_ADDR ((uintptr_t)host_canvas.data)
#define UI_STORAGE_ADDR 0x84170000u
#include "../source/app/xingshu_ui.c"

volatile uint32_t storage_state=STORAGE_READY,storage_assets=ASSET_FONT;
volatile uint32_t storage_last_error,storage_model_count=1;
ui_model_t storage_models[UI_MAX_MODELS]={{"YOLOV8N","YOLOv8n COCO80",1}};
volatile uint32_t gt911_irq_count=1,gt911_irq_timeouts,gt911_irq_faults,gt911_ready=1,gt911_io_errors;
static npu_status_t fake_npu;
static benchmark_status_t fake_benchmark;
static unsigned requested,host_tick,flushes,benchmark_requests;
TickType_t xTaskGetTickCount(void) { return host_tick; }
void console_lock(void) {}
void console_unlock(void) {}
void console_puts(const char *s) { (void)s; }
void console_puthex32(uint32_t v) { (void)v; }
void storage_request_reload(void) { storage_state=STORAGE_LOADING; }
int benchmark_request_run(void) {
    if(fake_benchmark.state>=BENCH_QUEUED && fake_benchmark.state<=BENCH_VALIDATION) return 0;
    ++benchmark_requests; fake_benchmark.state=BENCH_QUEUED; ++fake_benchmark.sequence; return 1;
}
void benchmark_snapshot(benchmark_status_t *s) { *s=fake_benchmark; }
void benchmark_export_uart(void) {}
void npu_snapshot(npu_status_t *s) { *s=fake_npu; }
int npu_request(unsigned mode) { requested=mode+1; return fake_npu.configured; }
void npu_export_uart(void) { requested=99; }
void lcd_service_flush(const uint16_t *p,uint16_t x0,uint16_t y0,uint16_t x1,uint16_t y1)
{
    assert(p==UI_FRAME && x0<=x1 && y0<=y1 && x1<320 && y1<480); ++flushes;
}
static void tap(uint16_t x,uint16_t y)
{
    xingshu_touch_submit(x,y,1); xingshu_ui_step();
    xingshu_touch_submit(0,0,0); xingshu_ui_step();
}
static void snapshot(const char *root,const char *name)
{
    char file[1200]; snprintf(file,sizeof(file),"%s/%s.ppm",root,name);
    FILE *out=fopen(file,"wb"); assert(out); fprintf(out,"P6\n320 480\n255\n");
    for (unsigned i=0;i<320*480;++i) {
        uint16_t v=UI_FRAME[i];
        fputc(((v>>11)&31)*255/31,out); fputc(((v>>5)&63)*255/63,out); fputc((v&31)*255/31,out);
    }
    fclose(out);
}
#define GUARDS(r) do { for(unsigned i=0;i<32;++i) assert(r.pre[i]==0xa5 && r.post[i]==0xa5); } while(0)
int main(int argc,char **argv)
{
    assert(argc==3);
    memset(&host_font,0xa5,sizeof(host_font)); memset(&host_frame,0xa5,sizeof(host_frame));
    memset(&host_wall,0xa5,sizeof(host_wall)); memset(&host_splash,0xa5,sizeof(host_splash));
    memset(&host_icons,0xa5,sizeof(host_icons)); memset(&host_canvas,0xa5,sizeof(host_canvas));
    FILE *font=fopen(argv[1],"rb"); assert(font);
    assert(fread(host_font.data,1,sizeof(host_font.data),font)==sizeof(host_font.data)); fclose(font);
    fake_npu=(npu_status_t){.state=NPU_READY,.configured=1,.weights_ready=1,.load_ms=8425,.config_us=18230,
        .hardware_us=58303,.hardware_cycles=5830330,.detections=4,.boxes=4};
    npu_metrics_reset(&fake_npu.timing,0);
    for (unsigned i=0;i<100;++i) npu_metrics_add(&fake_npu.timing,(uint64_t)i*8000000u,(uint64_t)i*8000000u+7500000u);
    xingshu_ui_init(); host_tick=1300; xingshu_ui_step(); assert(page==PAGE_HOME);
    tap(80,280); assert(page==PAGE_VISION); snapshot(argv[2],"npu_measurement");
    tap(70,395); assert(requested==2 && !modal);
    tap(230,395); assert(requested==3 && !modal);
    fake_npu.continuous=1; fake_npu.state=NPU_RUNNING; host_tick+=501; xingshu_ui_step();
    snapshot(argv[2],"npu_continuous"); tap(230,395); assert(requested==1);
    tap(260,460); tap(230,280); assert(page==PAGE_RESULTS); snapshot(argv[2],"npu_results");
    tap(100,405); assert(requested==99 && modal); tap(100,310); assert(!modal);
    fake_npu.configured=0; fake_npu.state=NPU_FAULT; fake_npu.timing.samples=0;
    tap(260,460); tap(80,280); assert(page==PAGE_VISION);
    tap(70,395); assert(modal); tap(100,310); assert(!modal);
    snapshot(argv[2],"npu_fault");
    fake_npu.configured=1; fake_npu.state=NPU_RUNNING; fake_npu.continuous=1;
    tap(260,460); tap(230,180); assert(page==PAGE_CPU); snapshot(argv[2],"cpu_npu_running");
    unsigned prior=requested; tap(160,415); assert(requested==prior && !benchmark_requests);
    tap(230,415); assert(requested==1 && !modal);
    fake_npu.state=NPU_READY; fake_npu.continuous=0; xingshu_ui_step();
    snapshot(argv[2],"cpu_npu_stopped"); tap(230,415); assert(requested==3);
    fake_npu.state=NPU_RUNNING; fake_npu.continuous=1;
    tap(80,415); assert(benchmark_requests==1 && bench_view.state==BENCH_QUEUED && !modal);
    snapshot(argv[2],"cpu_wait_npu");
    fake_npu.state=NPU_READY; fake_npu.continuous=0; xingshu_ui_step();
    prior=requested; tap(230,415); assert(modal && requested==prior);
    tap(100,310); assert(!modal);
    tap(80,415); assert(modal && benchmark_requests==1); tap(100,310);
    fake_benchmark.state=BENCH_PERFORMANCE; ++fake_benchmark.sequence; xingshu_ui_step();
    snapshot(argv[2],"cpu_measuring");
    fake_benchmark.state=BENCH_PASS; ++fake_benchmark.sequence;
    fake_benchmark.performance=(benchmark_run_t){.rate_milli=664127,.per_mhz_milli=5313,.crc_ok=1};
    fake_benchmark.validation.crc_ok=1; xingshu_ui_step(); snapshot(argv[2],"cpu_pass");
    tap(230,415); assert(requested==3 && !modal);
    tap(80,415); assert(benchmark_requests==2 && bench_view.state==BENCH_QUEUED);
    xingshu_touch_submit(65535,65535,1); xingshu_ui_step(); assert(!pressed);
    GUARDS(host_font); GUARDS(host_frame); GUARDS(host_wall); GUARDS(host_splash); GUARDS(host_icons); GUARDS(host_canvas);
    printf("PASS actual_GUI CPU_start_stop safe_benchmark_request busy_feedback rerun NPU_controls bounds flushes=%u synthetic_metrics_only\n",flushes);
    return 0;
}
