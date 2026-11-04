#include <stdint.h>
#include "FreeRTOS.h"
#include "task.h"
#include "console.h"
#include "lcd_service.h"
#include "storage_service.h"
#include "gt911.h"
#include "ui_memory.h"
#include "xingshu_ui.h"
#include "ui_font.h"
#include "benchmark_service.h"
#include "npu_service.h"

#define UI_RGB(r,g,b) ((uint16_t)((((uint16_t)(r)&248u)<<8)|(((uint16_t)(g)&252u)<<3)|((b)>>3)))
#define BG UI_RGB(9,16,29)
#define PANEL UI_RGB(20,35,53)
#define INK UI_RGB(233,241,248)
#define MUTED UI_RGB(153,174,195)
#define ACCENT UI_RGB(66,216,187)
#define AMBER UI_RGB(240,191,99)

enum { PAGE_BOOT, PAGE_HOME, PAGE_MODELS, PAGE_CPU, PAGE_VISION, PAGE_RESULTS, PAGE_DIAG, PAGE_SETTINGS };
typedef struct { uint16_t x,y; uint8_t down; } touch_event_t;
static touch_event_t touch_mailbox[32];
static volatile uint32_t touch_head,touch_tail;
volatile uint32_t xingshu_touch_drops;
static uint32_t page,ui_assets,seen_storage,model_offset;
static int selected_model=-1;
static int dirty_x0,dirty_y0,dirty_x1,dirty_y1;
static uint16_t last_x,last_y,start_x,start_y;
static uint8_t pressed,dragged,draw_mode,stroke,modal;
static uint8_t canvas_has_ink;
static int pressed_action;
static const char *modal_title,*modal_line1,*modal_line2;
static TickType_t boot_tick,last_event,last_diag;
static uint8_t redraw;
static benchmark_status_t bench_view;
static uint32_t seen_benchmark;
static TickType_t last_benchmark;
static npu_status_t npu_view;
static TickType_t last_npu;
static uint32_t seen_cpu_controls;
static void text(int x,int y,const char *value,uint16_t color,int scale);
static void button(int x,int y,int w,int h,const char *label,int enabled);
static void rect(int x,int y,int w,int h,uint16_t color);

static int benchmark_busy(void)
{
    return bench_view.state>=BENCH_QUEUED && bench_view.state<=BENCH_VALIDATION;
}
static uint32_t cpu_control_state(void)
{
    return (npu_view.continuous || npu_view.state==NPU_RUNNING) |
        (!!npu_view.configured<<1) | ((npu_view.state==NPU_FAULT)<<2) |
        ((npu_view.state==NPU_LOADING)<<3) | (benchmark_busy()<<4);
}
static void cpu_controls(void)
{
    int active=npu_view.continuous || npu_view.state==NPU_RUNNING;
    int ready=npu_view.configured && npu_view.state==NPU_READY && !benchmark_busy();
    rect(20,374,280,16,BG);
    text(20,374,"NPU",MUTED,1);
    text(60,374,active?"运行中":npu_view.state==NPU_FAULT?"故障":
         npu_view.configured?"已停止":"未就绪",active?ACCENT:MUTED,1);
    button(20,400,130,32,benchmark_busy()?"正在测评":
           bench_view.state==BENCH_IDLE?"开始实测":"重新实测",!benchmark_busy());
    button(170,400,130,32,active?"停止推理":"启动推理",active || ready);
    seen_cpu_controls=cpu_control_state();
}
static void decimal_text(int x,int y,uint32_t value,uint16_t color,int fractional)
{
    char buffer[16],reverse[11]; uint32_t n=0,j=0,whole=fractional?value/1000u:value;
    do { reverse[n++]=(char)('0'+whole%10u); whole/=10u; } while (whole);
    while (n) buffer[j++]=reverse[--n];
    if (fractional) {
        buffer[j++]='.'; buffer[j++]=(char)('0'+(value/100u)%10u);
        buffer[j++]=(char)('0'+(value/10u)%10u); buffer[j++]=(char)('0'+value%10u);
    }
    buffer[j]=0;
    text(x,y,buffer,color,1);
}

#ifndef XINGSHU_HOST_TEST
/* Exercise real SB/SH/SW transactions, including eviction beyond both caches.
 * Only the LCD-owned canvas/frame are touched, before the first GUI render. */
static void check_gui_ddr(void)
{
    volatile uint8_t *bytes=(volatile uint8_t *)(uintptr_t)UI_CANVAS_ADDR;
    volatile uint16_t *pixels=(volatile uint16_t *)(uintptr_t)UI_FRAME_ADDR;
    volatile uint32_t *words=(volatile uint32_t *)(uintptr_t)UI_CANVAS_ADDR;
    uint32_t i,fail=0;
    for (i=0;i<UI_CANVAS_BYTES;++i) bytes[i]=(uint8_t)(i^(i>>8)^0x5au);
    for (i=0;i<UI_PIXELS;++i) pixels[i]=(uint16_t)(i^(i>>16)^0xa55au);
    for (i=0;i<UI_PIXELS;++i)
        if (pixels[i]!=(uint16_t)(i^(i>>16)^0xa55au)) { fail=UI_FRAME_ADDR+2u*i; break; }
    for (i=0;!fail&&i<UI_CANVAS_BYTES;++i)
        if (bytes[i]!=(uint8_t)(i^(i>>8)^0x5au)) { fail=UI_CANVAS_ADDR+i; break; }
    for (i=0;i<UI_CANVAS_BYTES/4u;++i) words[i]=UINT32_C(0x12345678)^i;
    for (i=0;!fail&&i<UI_CANVAS_BYTES/4u;++i)
        if (words[i]!=(UINT32_C(0x12345678)^i)) { fail=UI_CANVAS_ADDR+4u*i; break; }
    console_lock(); console_puts(fail?"GUI_DDR_ACCESS_FAIL addr=":"GUI_DDR_SB_SH_SW_PASS bytes=");
    console_puthex32(fail?fail:UI_PIXELS*2u+UI_CANVAS_BYTES);
    console_puts("\r\n"); console_unlock();
    configASSERT(!fail);
}
#endif

static void dirty(int x,int y,int w,int h)
{
    if (x<dirty_x0) dirty_x0=x;
    if (y<dirty_y0) dirty_y0=y;
    if (x+w-1>dirty_x1) dirty_x1=x+w-1;
    if (y+h-1>dirty_y1) dirty_y1=y+h-1;
}
static void rect(int x,int y,int w,int h,uint16_t color)
{
    int xx,yy;
    if (x<0) { w+=x; x=0; } if (y<0) { h+=y; y=0; }
    if (x+w>320) w=320-x;
    if (y+h>480) h=480-y;
    if (w<=0||h<=0) return;
    for (yy=y;yy<y+h;++yy) for (xx=x;xx<x+w;++xx) UI_FRAME[yy*320+xx]=color;
    dirty(x,y,w,h);
}
static void panel(int x,int y,int w,int h,uint16_t color)
{
    rect(x+5,y,w-10,h,color); rect(x,y+5,w,h-10,color);
    rect(x+2,y+2,w-4,h-4,color);
}
static uint32_t next_code(const uint8_t **text)
{
    const uint8_t *p=*text; uint32_t code=*p++;
    if ((code&0xe0u)==0xc0u && p[0]) { code=((code&31u)<<6)|(p[0]&63u); ++p; }
    else if ((code&0xf0u)==0xe0u && p[0] && p[1]) {
        code=((code&15u)<<12)|((p[0]&63u)<<6)|(p[1]&63u); p+=2;
    }
    *text=p; return code;
}
static void text(int x,int y,const char *value,uint16_t color,int scale)
{
    const uint8_t *p=(const uint8_t *)value;
    while (*p) {
        uint32_t code=next_code(&p),width=8,row,col;
        const uint8_t *glyph=ui_ascii['?'-32];
        if (code>=32u && code<127u) glyph=ui_ascii[code-32u];
        else if (code>=128u) {
            uint32_t i;
            for (i=0;i<UI_GLYPH_COUNT;++i) if (ui_glyphs[i].unicode==code) {
                uint16_t gb=ui_glyphs[i].gb2312;
                if (ui_assets&ASSET_FONT) {
                    width=16u; glyph=UI_FONT+64u+(((gb>>8)-0xa1u)*94u+(gb&255u)-0xa1u)*32u;
                } else if (ui_glyphs[i].fallback!=UINT16_MAX) {
                    width=16u; glyph=ui_fallback[ui_glyphs[i].fallback];
                }
                break;
            }
        }
        if (x+(int)width*scale>320) break;
        for (row=0;row<16u;++row) for (col=0;col<width;++col)
            if (glyph[row*(width/8u)+col/8u]&(1u<<(col&7u)))
                rect(x+(int)col*scale,y+(int)row*scale,scale,scale,color);
        x+=(int)width*scale;
    }
}
static void benchmark_values(void)
{
    static const char *const names[]={"READY","WAIT / NPU","PERF / AUTO","VALID / AUTO","PASS","FAIL"};
    uint32_t state=bench_view.state;
    rect(132,158,156,16,PANEL); text(132,158,state<=BENCH_FAIL?names[state]:"ERROR",state==BENCH_PASS?ACCENT:AMBER,1);
    rect(180,222,108,16,PANEL); rect(180,254,108,16,PANEL);
    if (state==BENCH_PASS) {
        decimal_text(180,222,bench_view.performance.rate_milli,INK,1);
        decimal_text(180,254,bench_view.performance.per_mhz_milli,ACCENT,1);
    } else { text(180,222,"--",MUTED,1); text(180,254,"--",MUTED,1); }
    rect(100,286,188,16,PANEL);
    text(100,286,bench_view.performance.crc_ok?"P:PASS":"P:WAIT",MUTED,1);
    text(200,286,bench_view.validation.crc_ok?"V:PASS":state==BENCH_FAIL?"V:FAIL":"V:WAIT",MUTED,1);
    rect(180,318,108,16,PANEL); decimal_text(180,318,bench_view.elapsed_ms,INK,1);
}
static void npu_values(void)
{
    static const char *const states[]={"LOADING","READY","RUNNING","FAULT"};
    rect(156,148,132,16,PANEL);
    text(156,148,npu_view.state<=NPU_FAULT?states[npu_view.state]:"ERROR",
         npu_view.state==NPU_FAULT?AMBER:ACCENT,1);
    const uint32_t values[]={npu_view.hardware_us,npu_view.timing.last_us,
        npu_view.timing.average_us,npu_view.timing.fps_milli,npu_view.timing.samples,npu_view.boxes};
    for (unsigned i=0;i<6;++i) {
        int y=180+(int)i*32;
        rect(180,y,108,16,PANEL);
        if (npu_view.timing.samples) decimal_text(180,y,values[i],INK,i<4u);
        else text(180,y,"--",MUTED,1);
    }
    int enabled=npu_view.configured && npu_view.state!=NPU_FAULT;
    button(20,382,130,32,"单次测试",enabled && !npu_view.continuous && npu_view.state!=NPU_RUNNING);
    button(170,382,130,32,npu_view.continuous?"停止测试":"连续测试",enabled);
    rect(20,420,280,16,BG); text(20,420,"Load(s)",MUTED,1);
    decimal_text(84,420,npu_view.load_ms,INK,1);
    text(170,420,"Cfg(ms)",MUTED,1); decimal_text(234,420,npu_view.config_us,INK,1);
}
static void npu_results_values(void)
{
    uint32_t values[]={npu_view.timing.samples,npu_view.timing.last_us,npu_view.timing.average_us,
        npu_view.timing.min_us,npu_view.timing.max_us,npu_view.timing.fps_milli,npu_view.detections};
    for (unsigned i=0;i<7;++i) {
        int y=156+(int)i*28;
        rect(180,y,108,16,PANEL);
        if (npu_view.timing.samples) decimal_text(180,y,values[i],INK,i>0u&&i<6u);
        else text(180,y,"--",MUTED,1);
    }
}
static void hex_text(int x,int y,uint32_t value,uint16_t color)
{
    static const char digits[]="0123456789abcdef";
    char buf[9]; uint32_t i;
    for (i=0;i<8u;++i) buf[i]=digits[(value>>(28u-4u*i))&15u];
    buf[8]=0; text(x,y,buf,color,1);
}
static void blit(int x,int y,int w,int h,const uint16_t *source)
{
    int xx,yy;
    for (yy=0;yy<h;++yy) for (xx=0;xx<w;++xx) UI_FRAME[(y+yy)*320+x+xx]=source[yy*w+xx];
    dirty(x,y,w,h);
}
static void button(int x,int y,int w,int h,const char *label,int enabled)
{
    panel(x,y,w,h,enabled?UI_RGB(25,79,78):UI_RGB(35,46,60)); text(x+12,y+(h-16)/2,label,enabled?ACCENT:MUTED,1);
}
static void heading(const char *title,const char *subtitle)
{
    text(20,58,title,INK,2); text(20,104,subtitle,MUTED,1);
}
static void navigate(uint32_t next)
{
    page=next; pressed=0; stroke=0; redraw=1;
    console_lock(); console_puts("XINGSHU_PAGE="); console_puthex32(next); console_puts("\r\n"); console_unlock();
}
static void dialog(const char *title,const char *a,const char *b)
{
    modal=1; modal_title=title; modal_line1=a; modal_line2=b; redraw=1;
}
static int is_lenet(void)
{
    const char *p; const char *q="LENET5";
    if (storage_state==STORAGE_LOADING || selected_model<0 || (uint32_t)selected_model>=storage_model_count) return 0;
    p=storage_models[selected_model].id;
    while (*p && *p==*q) { ++p; ++q; } return *p==*q;
}
static void diagnostics_values(void)
{
    rect(176,200,112,16,PANEL); hex_text(176,200,(uint32_t)xTaskGetTickCount(),INK);
    rect(176,232,112,16,PANEL); text(176,232,gt911_ready?"READY":"WAIT",gt911_ready?ACCENT:AMBER,1);
    rect(176,264,112,16,PANEL); hex_text(176,264,gt911_irq_count,INK);
    rect(176,296,112,16,PANEL); hex_text(176,296,gt911_irq_faults+gt911_io_errors,INK);
    rect(176,328,112,16,PANEL); hex_text(176,328,xingshu_touch_drops,INK);
}
static void clear_canvas(void)
{
    uint32_t i;
    for (i=0;i<UI_CANVAS_BYTES;++i) UI_CANVAS[i]=0;
    canvas_has_ink=0;
}
static void render_canvas(void)
{
    uint32_t i;
    rect(48,196,224,156,BG);
    for (i=0;i<224u*156u;++i) if (UI_CANVAS[i/8u]&(1u<<(i&7u)))
        rect(48+(int)(i%224u),196+(int)(i/224u),1,1,INK);
    if (!canvas_has_ink) text(64,256,"在此手写数字",MUTED,1);
}
static void render_page(void)
{
    uint32_t i;
    ui_assets=(storage_state==STORAGE_LOADING)?0u:storage_assets;
    if (page==PAGE_BOOT && (ui_assets&ASSET_SPLASH)) blit(0,0,320,480,UI_SPLASH);
    else if (ui_assets&ASSET_WALL) blit(0,0,320,480,UI_WALL);
    else rect(0,0,320,480,BG);
    if (page!=PAGE_BOOT) {
        text(20,16,"星枢",ACCENT,1); text(160,16,"FreeRTOS / NPU100",MUTED,1);
        rect(20,440,280,1,UI_RGB(33,52,73)); text(20,454,"返回",MUTED,1); text(236,454,"控制台",ACCENT,1);
    }
    switch (page) {
    case PAGE_BOOT:
        if (!(ui_assets&ASSET_SPLASH)) { panel(136,118,48,48,ACCENT); rect(148,130,24,24,BG); }
        text(128,204,"星枢",INK,2); text(80,256,"边缘视觉与智能感知",MUTED,1);
        panel(40,302,240,6,PANEL); rect(40,302,storage_state==STORAGE_LOADING?72:240,6,ACCENT);
        if (storage_state==STORAGE_LOADING) {
            text(48,338,"正在检查SD系统资源",INK,1); text(48,374,"请稍候",MUTED,1);
        } else if (storage_state==STORAGE_ERROR) {
            text(32,330,"资源缺失或校验失败",AMBER,1); text(32,354,"请解压SYSTEM到SD根目录",MUTED,1);
            button(32,382,256,36,"重新读取SD卡",1); button(32,428,256,32,"继续进入控制台",1);
        } else {
            text(48,338,"系统资源加载完成",ACCENT,1); text(48,374,"NPU正在配置",AMBER,1);
            text(48,406,"正在进入控制台",MUTED,1);
        }
        break;
    case PAGE_HOME: {
        static const char *const labels[6]={"模型中心","CPU实测","视觉推理","测试结果","硬件诊断","系统设置"};
        heading("星枢控制台","CPU控制与边缘智能");
        for (i=0;i<6u;++i) {
            int x=20+(int)(i%2u)*150,y=140+(int)(i/2u)*100;
            panel(x,y,130,90,PANEL);
            if (ui_assets&ASSET_ICON(i)) blit(x+41,y+6,48,48,UI_ICONS+i*UI_ICON_PIXELS);
            else { panel(x+49,y+12,32,32,ACCENT); rect(x+57,y+20,16,16,PANEL); }
            text(x+24,y+64,labels[i],INK,1);
        }
        break;
    }
    case PAGE_MODELS:
        heading("模型中心","从SD卡扫描模型目录");
        if (storage_state==STORAGE_LOADING) text(36,180,"资源加载中",AMBER,1);
        else if (!storage_model_count) { text(36,180,"未找到模型目录",MUTED,1); text(36,214,"SYSTEM/MODELS",ACCENT,1); }
        else for (i=0;i<2u && model_offset+i<storage_model_count;++i) {
            uint32_t n=model_offset+i; int y=140+(int)i*122;
            panel(20,y,280,110,PANEL); text(36,y+14,storage_models[n].name,ACCENT,1);
            text(36,y+42,storage_models[n].declared_installed?"已声明安装 待校验":"模型资源未安装",MUTED,1);
            text(36,y+76,selected_model==(int)n?"已选为目标":"点击选择目标模型",selected_model==(int)n?ACCENT:INK,1);
        }
        button(20,392,130,32,"上一页",1); button(170,392,130,32,"下一页",1);
        break;
    case PAGE_CPU:
        heading("CPU实测","CoreMark / O3 / FreeRTOS"); panel(20,140,280,214,PANEL);
        text(36,158,"运行状态",MUTED,1); text(36,190,"CPU 125 MHz / GCC -O3",INK,1);
        text(36,222,"CoreMark/s",MUTED,1); text(36,254,"CoreMark/MHz",MUTED,1);
        text(36,286,"CRC",MUTED,1); text(36,318,"总耗时(s)",MUTED,1); benchmark_values();
        text(20,356,"测评将停止NPU连续推理",AMBER,1);
        cpu_controls(); break;
    case PAGE_VISION:
        heading("NPU推理实测","YOLOv8n / HDMI RGB565"); panel(20,134,280,238,PANEL);
        text(32,148,"运行状态",MUTED,1); text(32,180,"NPU执行(ms)",MUTED,1);
        text(32,212,"端到端(ms)",MUTED,1); text(32,244,"平均(ms)",MUTED,1);
        text(32,276,"实际FPS",MUTED,1); text(32,308,"完成帧数",MUTED,1);
        text(32,340,"显示框数",MUTED,1); npu_values(); break;
    case PAGE_RESULTS:
        heading("NPU测试结果","端到端计时 / 画框提交"); panel(20,140,280,222,PANEL);
        text(36,156,"有效帧数",MUTED,1); text(36,184,"最近(ms)",MUTED,1);
        text(36,212,"平均(ms)",MUTED,1); text(36,240,"最短(ms)",MUTED,1);
        text(36,268,"最长(ms)",MUTED,1); text(36,296,"实际FPS",MUTED,1);
        text(36,324,"候选框数",MUTED,1); npu_results_values();
        button(20,388,280,44,"UART导出报告",npu_view.timing.samples!=0u); break;
    case PAGE_DIAG:
        heading("硬件诊断","D750 / LCD / touch IRQ2"); panel(20,140,280,214,PANEL);
        text(36,160,"CPU配置",MUTED,1); text(176,160,"125 MHz",INK,1);
        text(36,200,"运行节拍",MUTED,1); text(36,232,"触摸状态",MUTED,1);
        text(36,264,"触摸IRQ",MUTED,1); text(36,296,"触摸错误",MUTED,1); text(36,328,"输入丢弃",MUTED,1);
        diagnostics_values(); text(20,376,storage_state==STORAGE_READY?"SD资源正常":"SD资源异常或加载中",storage_state==STORAGE_READY?ACCENT:AMBER,1);
        text(20,408,npu_view.state==NPU_FAULT?"NPU错误 请导出报告":npu_view.configured?"NPU 100MHz 已配置":"NPU等待SD权重",MUTED,1); break;
    case PAGE_SETTINGS:
        heading("系统设置","星枢 / 资源包v2"); panel(20,140,280,186,PANEL);
        text(36,160,"屏幕       320x480",INK,1); text(36,194,"系统目录   SD:/SYSTEM",INK,1);
        text(36,228,"结果导出   UART到PC",INK,1); text(36,262,"GUI   FreeRTOS / O3 / DDR",INK,1);
        text(36,296,"文件系统   只读",MUTED,1);
        button(20,352,280,40,"重新读取SD系统资源",1); button(20,404,280,30,"关于星枢",1); break;
    }
    if (modal) {
        panel(12,164,296,178,UI_RGB(28,49,65)); text(28,184,modal_title,ACCENT,1);
        text(28,224,modal_line1,INK,1); text(28,254,modal_line2,MUTED,1);
        button(28,294,264,32,"知道了",1);
    }
}
static int hit_action(uint16_t x,uint16_t y)
{
    if (modal) return y>=294u && y<=326u?1:0;
    if (page!=PAGE_BOOT && y>=440u) return 2;
    if (page==PAGE_HOME && x>=20u && x<300u && y>=140u && y<430u) {
        uint32_t col=(x>=170u),row=(y-140u)/100u;
        if ((col?(x<300u):(x<150u)) && (y-140u)%100u<90u) return 10+(int)(row*2u+col);
    }
    if (page==PAGE_BOOT && storage_state==STORAGE_ERROR) {
        if (y>=382u&&y<=418u) return 20;
        if (y>=428u&&y<=460u) return 21;
    }
    if (page==PAGE_MODELS) {
        if (storage_state!=STORAGE_LOADING && y>=140u&&y<372u && (y-140u)%122u<110u) {
            uint32_t n=model_offset+(y-140u)/122u;
            if (n<storage_model_count) return 30+(int)n;
        }
        if (y>=392u&&y<=424u) return x<160u?40:41;
    }
    if (page==PAGE_CPU && y>=400u&&y<=432u && x>=20u && x<300u) {
        if (x<150u) return 50;
        if (x>=170u) return 51;
    }
    if (page==PAGE_VISION) {
        if (y>=382u&&y<=414u) return x<160u?63:64;
    }
    if (page==PAGE_RESULTS&&y>=388u&&y<=432u) return 70;
    if (page==PAGE_SETTINGS) {
        if (y>=352u&&y<=392u) return 20;
        if (y>=404u&&y<=434u) return 80;
    }
    return 0;
}
static void activate(int action)
{
    if (!action) return;
    if (action==1) { modal=0; redraw=1; return; }
    if (action==2||action==21) { navigate(PAGE_HOME); return; }
    if (action>=10&&action<=15) { navigate(PAGE_MODELS+(uint32_t)(action-10)); return; }
    if (action==20) {
        storage_request_reload(); selected_model=-1; model_offset=0; navigate(PAGE_BOOT); return;
    }
    if (action>=30&&action<38) {
        selected_model=action-30; draw_mode=0; clear_canvas(); redraw=1;
        dialog("目标模型已选择","当前硬件支持YOLOv8n","其他模型暂不执行"); return;
    }
    if (action==40) { if (model_offset>=2u) model_offset-=2u; redraw=1; return; }
    if (action==41) { if (model_offset+2u<storage_model_count) model_offset+=2u; redraw=1; return; }
    if (action==50) {
        if (benchmark_request_run()) { benchmark_snapshot(&bench_view); redraw=1; }
        else dialog("测评正在进行","请等待本轮测试完成","完成后可以重新实测");
        return;
    }
    if (action==51) {
        npu_snapshot(&npu_view);
        unsigned mode=(npu_view.continuous || npu_view.state==NPU_RUNNING)?0u:2u;
        if (mode && benchmark_busy())
            dialog("CPU测评正在进行","请等待本轮测试完成","完成后可启动推理");
        else if (!npu_request(mode))
            dialog("NPU尚未就绪","请检查SD权重和视频输入","稍后可重新启动推理");
        else redraw=1;
        return;
    }
    if (action==60) {
        if (is_lenet()) { draw_mode=!draw_mode; redraw=1; }
        else dialog("请选择LeNet模型","手写输入用于数字识别","其他模型使用匹配输入");
    }
    if (action==61) { clear_canvas(); rect(48,196,224,156,BG); }
    if (action==62) dialog("手写预处理","后续缩放并居中到28x28","当前可绘图 尚未推理");
    if (action==63) {
        if (!npu_request(1)) dialog("NPU尚未就绪","请检查SD权重和视频输入","CPU测评时暂停推理测试");
        else redraw=1;
    }
    if (action==64) {
        if (!npu_request(npu_view.continuous?0u:2u))
            dialog("NPU尚未就绪","请检查SD权重和视频输入","CPU测评时暂停推理测试");
        else redraw=1;
    }
    if (action==70) {
        if (npu_view.timing.samples) { npu_export_uart(); dialog("UART报告已输出","包含硬件与端到端周期","统计包含调度和画框提交"); }
        else dialog("没有可导出的结果","请先执行NPU实测","完成后显示实际推理成绩");
    }
    if (action==80) dialog("星枢","FPGA异构计算系统","RISC-V控制与边缘智能");
}
static int in_canvas(uint16_t x,uint16_t y)
{
    return x>=48u&&x<272u&&y>=196u&&y<352u;
}
static void draw_dot(int x,int y)
{
    int a=x-2,b=y-2,w=5,h=5,xx,yy;
    if (a<48) { w-=48-a; a=48; } if (b<196) { h-=196-b; b=196; }
    if (a+w>272) w=272-a;
    if (b+h>352) h=352-b;
    for (yy=b;yy<b+h;++yy) for (xx=a;xx<a+w;++xx) {
        uint32_t bit=(uint32_t)(yy-196)*224u+(uint32_t)(xx-48);
        UI_CANVAS[bit/8u]|=(uint8_t)(1u<<(bit&7u));
    }
    canvas_has_ink=1;
    rect(a,b,w,h,INK);
}
static void draw_line(int x0,int y0,int x1,int y1)
{
    int dx=x1>x0?x1-x0:x0-x1,dy=y1>y0?y0-y1:y1-y0;
    int sx=x0<x1?1:-1,sy=y0<y1?1:-1,error=dx+dy;
    for (;;) {
        int e2; draw_dot(x0,y0); if (x0==x1&&y0==y1) break;
        e2=2*error;
        if (e2>=dy) { error+=dy; x0+=sx; }
        if (e2<=dx) { error+=dx; y0+=sy; }
    }
}
void xingshu_touch_submit(uint16_t x,uint16_t y,uint8_t down)
{
    uint32_t next;
    if (down && (x>=320u||y>=480u)) down=2u;
    taskENTER_CRITICAL(); next=(touch_head+1u)&31u;
    if (next==touch_tail) { touch_tail=touch_head; down=2u; ++xingshu_touch_drops; }
    touch_mailbox[touch_head].x=x; touch_mailbox[touch_head].y=y; touch_mailbox[touch_head].down=down;
    touch_head=next; taskEXIT_CRITICAL();
}
static void process_touch(touch_event_t event)
{
    uint16_t x=event.x,y=event.y;
    last_event=xTaskGetTickCount();
    if (event.down==2u) { pressed=0; stroke=0; return; }
    if (!event.down) {
        if (pressed && !stroke && !dragged && pressed_action==hit_action(last_x,last_y)) activate(pressed_action);
        pressed=0; stroke=0; return;
    }
    if (!pressed) {
        pressed=1; dragged=0; start_x=x; start_y=y; pressed_action=hit_action(x,y);
        stroke=!modal&&page==PAGE_VISION&&draw_mode&&is_lenet()&&in_canvas(x,y);
        if (stroke) { if (!canvas_has_ink) rect(48,196,224,156,BG); draw_dot(x,y); }
    } else {
        if ((x>start_x?x-start_x:start_x-x)>24 || (y>start_y?y-start_y:start_y-y)>24) dragged=1;
        if (stroke&&in_canvas(x,y)&&in_canvas(last_x,last_y)) draw_line(last_x,last_y,x,y);
    }
    last_x=x; last_y=y;
}
void xingshu_ui_init(void)
{
#ifndef XINGSHU_HOST_TEST
    check_gui_ddr();
#endif
    page=PAGE_BOOT; ui_assets=0; seen_storage=UINT32_MAX; model_offset=0; selected_model=-1;
    touch_head=touch_tail=0; pressed=stroke=modal=draw_mode=0;
    seen_benchmark=UINT32_MAX; last_benchmark=0;
    seen_cpu_controls=UINT32_MAX;
    clear_canvas();
    console_lock(); console_puts("GUI_CANVAS_INIT_DONE\r\n"); console_unlock();
    dirty_x0=320; dirty_y0=480; dirty_x1=dirty_y1=-1; redraw=1;
    xingshu_ui_step();
}
void xingshu_ui_step(void)
{
    TickType_t now=xTaskGetTickCount();
    benchmark_snapshot(&bench_view);
    npu_snapshot(&npu_view);
    if (seen_benchmark!=bench_view.sequence) {
        seen_benchmark=bench_view.sequence;
        if (page==PAGE_CPU || page==PAGE_RESULTS) redraw=1;
    }
    if (seen_storage!=storage_state) {
        seen_storage=storage_state; redraw=1; boot_tick=now;
    }
    if (page==PAGE_BOOT && storage_state==STORAGE_READY && now-boot_tick>=pdMS_TO_TICKS(1200u)) {
        navigate(PAGE_HOME); console_lock(); console_puts("XINGSHU_GUI_READY\r\n"); console_unlock();
    }
    if (pressed && now-last_event>pdMS_TO_TICKS(1000u)) { pressed=0; stroke=0; }
    for (;;) {
        touch_event_t event;
        taskENTER_CRITICAL();
        if (touch_tail==touch_head) { taskEXIT_CRITICAL(); break; }
        event=touch_mailbox[touch_tail]; touch_tail=(touch_tail+1u)&31u; taskEXIT_CRITICAL();
        process_touch(event);
    }
    if (redraw) {
        console_lock(); console_puts("GUI_RENDER_BEGIN\r\n"); console_unlock();
        render_page(); redraw=0; last_diag=now;
        console_lock(); console_puts("GUI_RENDER_DONE\r\n"); console_unlock();
    }
    else if (page==PAGE_DIAG&&!modal&&now-last_diag>=pdMS_TO_TICKS(1000u)) { diagnostics_values(); last_diag=now; }
    else if (page==PAGE_CPU&&!modal&&benchmark_busy()&&now-last_benchmark>=pdMS_TO_TICKS(1000u)) {
        benchmark_values(); last_benchmark=now;
    }
    else if ((page==PAGE_VISION||page==PAGE_RESULTS)&&!modal&&now-last_npu>=pdMS_TO_TICKS(500u)) {
        if (page==PAGE_VISION) npu_values(); else npu_results_values();
        last_npu=now;
    }
    if (page==PAGE_CPU && !modal && seen_cpu_controls!=cpu_control_state()) cpu_controls();
    if (dirty_x1>=dirty_x0 && dirty_y1>=dirty_y0) {
        lcd_service_flush(UI_FRAME,(uint16_t)dirty_x0,(uint16_t)dirty_y0,(uint16_t)dirty_x1,(uint16_t)dirty_y1);
        dirty_x0=320; dirty_y0=480; dirty_x1=dirty_y1=-1;
    }
}
