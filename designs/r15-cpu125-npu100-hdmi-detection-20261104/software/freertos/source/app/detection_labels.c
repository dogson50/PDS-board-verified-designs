#include <stdint.h>
#include "detection_labels.h"
#include "npu_service.h"
#include "benchmark_service.h"
#include "ui_font.h"

#define LABEL_WIDTH 320u
#define LABEL_ROWS 16u
#define LABEL_HEIGHT 32u
#define VIDEO_WIDTH 1280u
#define VIDEO_HEIGHT 720u
#define VIDEO_BANK_BYTES UINT32_C(0x01000000)
#define VIDEO_CPU_BASE UINT32_C(0x80000000)
_Static_assert(VIDEO_WIDTH*2u%64u==0,"cache lines must not cross video rows");

static const char *const class_names[80]={
    "person","bicycle","car","motorcycle","airplane","bus","train","truck","boat","traffic light",
    "fire hydrant","stop sign","parking meter","bench","bird","cat","dog","horse","sheep","cow",
    "elephant","bear","zebra","giraffe","backpack","umbrella","handbag","tie","suitcase","frisbee",
    "skis","snowboard","sports ball","kite","baseball bat","baseball glove","skateboard","surfboard","tennis racket","bottle",
    "wine glass","cup","fork","knife","spoon","bowl","banana","apple","sandwich","orange",
    "broccoli","carrot","hot dog","pizza","donut","cake","chair","couch","potted plant","bed",
    "dining table","toilet","tv","laptop","mouse","remote","keyboard","cell phone","microwave","oven",
    "toaster","sink","refrigerator","book","clock","vase","scissors","teddy bear","hair drier","toothbrush"
};
typedef struct {
    uint16_t x,y,width;
    char text[24];
    uint32_t pixels[LABEL_ROWS][LABEL_WIDTH/2u];
} label_t;
static label_t labels[DETECTION_LABELS_MAX];
static unsigned label_count;
static uint32_t label_refreshes,label_maximum_us;

const char *npu_class_name(unsigned class_id)
{
    return class_id<80u?class_names[class_id]:"unknown";
}
unsigned npu_confidence_percent(uint16_t score)
{
    return ((uint32_t)score*100u+32768u)/65536u;
}
#ifdef R15_LABELS_HOST_TEST
extern volatile uint32_t *host_video_word(uint32_t address);
extern void host_video_publish(void);
#define VIDEO_WORD(address) host_video_word(address)
static void publish(void) { host_video_publish(); }
#else
#define VIDEO_WORD(address) ((volatile uint32_t *)(uintptr_t)(address))
static void publish(void)
{
    /* Frozen Vexii FENCE.I flushes/invalidates L1; video bypasses L2. */
    __asm__ volatile("fence rw,rw\nfence.i\nfence iorw,iorw" ::: "memory");
}
#endif
static unsigned format_label(char *out,unsigned class_id,uint16_t score)
{
    const char *name=npu_class_name(class_id);
    unsigned length=0,percent=npu_confidence_percent(score);
    while (*name && length<18u) out[length++]=*name++;
    out[length++]=' ';
    if (percent==100u) out[length++]='1';
    if (percent>=10u) out[length++]=(char)('0'+percent/10u%10u);
    out[length++]=(char)('0'+percent%10u); out[length++]='%'; out[length]=0;
    return length;
}
static int overlaps(unsigned x,unsigned y,unsigned width,unsigned prior)
{
    for (unsigned i=0;i<prior;++i)
        if (x<labels[i].x+labels[i].width && labels[i].x<x+width &&
            y<labels[i].y+LABEL_HEIGHT && labels[i].y<y+LABEL_HEIGHT) return 1;
    return 0;
}
static void prepare_labels(const npu_detection_t *records,unsigned count)
{
    label_count=count<DETECTION_LABELS_MAX?count:DETECTION_LABELS_MAX;
    for (unsigned i=0;i<label_count;++i) {
        label_t *label=&labels[i];
        unsigned length=format_label(label->text,records[i].class_id,records[i].score);
        unsigned width=(length*16u+31u)&~31u;
        if (width>LABEL_WIDTH) width=LABEL_WIDTH;
        unsigned x=records[i].x0&~31u;
        if (x>VIDEO_WIDTH-width) x=VIDEO_WIDTH-width;
        unsigned y=records[i].y0>=LABEL_HEIGHT+2u?records[i].y0-LABEL_HEIGHT-2u:records[i].y0+2u;
        if (y>VIDEO_HEIGHT-LABEL_HEIGHT) y=VIDEO_HEIGHT-LABEL_HEIGHT;
        y&=~1u;
        unsigned initial=y;
        for (unsigned attempt=0;attempt<20u && overlaps(x,y,width,i);++attempt)
            y=(initial+(attempt+1u)*(LABEL_HEIGHT+2u))%(VIDEO_HEIGHT-LABEL_HEIGHT+2u);
        label->x=(uint16_t)x; label->y=(uint16_t)y; label->width=(uint16_t)width;
        for (unsigned row=0;row<LABEL_ROWS;++row)
            for (unsigned word=0;word<width/2u;++word) {
                unsigned character=word/8u,column=word%8u;
                uint8_t bits=character<length?ui_ascii[(unsigned)label->text[character]-32u][row]:0;
                label->pixels[row][word]=bits&(1u<<column)?UINT32_MAX:0;
            }
    }
}
static void render_bank(unsigned bank)
{
    if (!label_count || bank>=3u) return;
    for (unsigned i=0;i<label_count;++i) {
        const label_t *label=&labels[i];
        for (unsigned row=0;row<LABEL_ROWS;++row) {
            /* R15 camera reads exactly [bank+5120*r, +2560) for r=0..359.
               Write only odd source rows, including whole aligned cache lines. */
            unsigned y=label->y+row*2u+1u;
            uint32_t address=VIDEO_CPU_BASE+bank*VIDEO_BANK_BYTES+(y*VIDEO_WIDTH+label->x)*2u;
            volatile uint32_t *destination=VIDEO_WORD(address);
            for (unsigned word=0;word<label->width/2u;++word)
                destination[word]=label->pixels[row][word];
        }
    }
    publish();
}
void npu_labels_metrics(uint32_t *refreshes,uint32_t *maximum_us)
{
    taskENTER_CRITICAL(); *refreshes=label_refreshes; *maximum_us=label_maximum_us; taskEXIT_CRITICAL();
}
void npu_labels_task(void *argument)
{
    (void)argument;
    uint32_t seen=UINT32_MAX;
    unsigned bank=0;
    for (;;) {
        npu_status_t snapshot; benchmark_status_t benchmark;
        npu_snapshot(&snapshot); benchmark_snapshot(&benchmark);
        if (snapshot.labels_enabled && snapshot.state!=NPU_FAULT &&
            !(benchmark.state>=BENCH_QUEUED && benchmark.state<=BENCH_VALIDATION)) {
            if (seen!=snapshot.label_sequence) {
                prepare_labels(snapshot.records,snapshot.boxes); seen=snapshot.label_sequence;
            }
            if (label_count) {
                uint64_t begin=npu_cpu_cycles();
                render_bank(bank); bank=bank==2u?0u:bank+1u;
                uint32_t us=npu_elapsed_us(npu_cpu_cycles()-begin);
                taskENTER_CRITICAL(); ++label_refreshes;
                if (us>label_maximum_us) label_maximum_us=us;
                taskEXIT_CRITICAL();
            }
        }
        /* Rotate banks at video-scale cadence to bound shared DDR traffic. */
        vTaskDelay(pdMS_TO_TICKS(8));
    }
}
