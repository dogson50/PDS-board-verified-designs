#include <stdint.h>
#include "npu_service.h"
#include "npu_program.h"
#include "sd_model.h"
#include "console.h"
#include "storage_service.h"
#include "benchmark_service.h"
#include "soc.h"

#define NPU ((volatile uint32_t *)0x10003000u)
static npu_status_t status={.state=NPU_LOADING,.labels_enabled=1};
static volatile uint32_t commands, irq_claimed, irq_count;
static uint32_t stop_pending;
static TaskHandle_t waiter;
static uint64_t frame_begin;
#ifdef R15_SERVICE_HOST_TEST
extern uint32_t host_npu_read(uint32_t offset);
extern void host_npu_write(uint32_t offset,uint32_t value);
extern uint64_t host_cpu_cycles(void);
extern void host_irq_claim(void);
extern void host_irq_eoi(void);
static void order(void) {}
static uint32_t rd(uint32_t offset) { return host_npu_read(offset); }
static void wr(uint32_t offset,uint32_t value) { host_npu_write(offset,value); }
uint64_t npu_cpu_cycles(void) { return host_cpu_cycles(); }
static void claim_irq(void) { host_irq_claim(); }
static void eoi_irq(void) { host_irq_eoi(); }
#else
static void order(void) { __asm__ volatile("fence iorw,iorw" ::: "memory"); }
static uint32_t rd(uint32_t offset) { uint32_t v=NPU[offset/4]; order(); return v; }
static void wr(uint32_t offset,uint32_t v) { NPU[offset/4]=v; order(); }
uint64_t npu_cpu_cycles(void)
{
    uint32_t hi,lo,again;
    do {
        __asm__ volatile("csrr %0,mcycleh":"=r"(hi));
        __asm__ volatile("csrr %0,mcycle":"=r"(lo));
        __asm__ volatile("csrr %0,mcycleh":"=r"(again));
    } while (hi!=again);
    return (uint64_t)hi<<32 | lo;
}
static void claim_irq(void) { SOC_IRQ_CLEAR=SOC_IRQ_NPU; order(); }
static void eoi_irq(void) { SOC_IRQ_EOI=1u; order(); }
#endif
static int cpu_benchmark_active(void)
{
    benchmark_status_t s; benchmark_snapshot(&s);
    return s.state>=BENCH_QUEUED && s.state<=BENCH_VALIDATION;
}
int npu_is_active(void)
{
    int active;
    taskENTER_CRITICAL();
    active=status.state==NPU_RUNNING || status.continuous || stop_pending || (commands&3u) ||
           (status.weights_ready && !status.configured && status.state!=NPU_FAULT) ||
           (rd(0x80)&3u) || (rd(4)&8u);
    taskEXIT_CRITICAL(); return active;
}
int npu_storage_begin(void)
{
    int ok=0;
    taskENTER_CRITICAL();
    if (status.state!=NPU_RUNNING && !status.continuous && !(commands&3u) &&
        !(status.weights_ready && !status.configured && status.state!=NPU_FAULT) &&
        !(rd(0x80)&3u) && !(rd(4)&8u)) {
        status.state=NPU_LOADING; status.weights_ready=0; status.configured=0;
        status.last_error=0; ++status.sequence; ok=1;
    }
    taskEXIT_CRITICAL(); return ok;
}
void npu_storage_complete(uint32_t error,uint32_t bytes,uint64_t cycles)
{
    taskENTER_CRITICAL();
    status.weight_bytes=bytes; status.load_ms=npu_elapsed_us(cycles)/1000u;
    status.weights_ready=!error; status.last_error=error;
    status.state=error?NPU_FAULT:NPU_LOADING; ++status.sequence;
    taskEXIT_CRITICAL();
}
void sd_model_progress(uint32_t completed,uint32_t total)
{
    (void)completed; (void)total; vTaskDelay(1);
}
int npu_request(unsigned mode)
{
    int ok=0;
    if (mode>2u || (mode && cpu_benchmark_active())) return 0;
    taskENTER_CRITICAL();
    if (!mode || (status.weights_ready && status.configured && status.state==NPU_READY)) {
        commands=mode==0u?4u:mode==1u?1u:2u; ok=1;
        if (waiter) xTaskNotifyGive(waiter);
    }
    taskEXIT_CRITICAL(); return ok;
}
void npu_uart_receive(uint8_t byte)
{
    if (byte=='n') commands|=1u;
    if (byte=='l') commands|=2u;
    if (byte=='x') commands|=4u;
    if (byte=='s') commands|=8u;
    if (byte=='v') commands|=16u;
}
void npu_irq_from_isr(BaseType_t *higher_woken)
{
    ++irq_count;
    /* Keep a persistent source claimed until its task drains it. UART0 and
       machine timer interrupts remain available; no repeated level storm. */
    if (!irq_claimed) { claim_irq(); irq_claimed=1; }
    if (waiter) vTaskNotifyGiveFromISR(waiter,higher_woken);
}
void npu_snapshot(npu_status_t *out)
{
    taskENTER_CRITICAL(); *out=status; out->irq_count=irq_count; taskEXIT_CRITICAL();
}
static void field(const char *name,uint32_t value)
{
    console_puts(name); console_puthex32(value);
}
void npu_export_uart(void)
{
    npu_status_t s; npu_snapshot(&s);
    uint32_t refreshes,maximum_us; npu_labels_metrics(&refreshes,&maximum_us);
    console_lock();
    console_puts("NPU_R15_MEASURE cpu_hz=125000000 npu_hz=100000000 end_to_end=start_to_overlay_commit excludes_scanout=1\r\n");
    field("NPU_STATUS state=",s.state); field(" error=",s.last_error);
    field(" weights=",s.weight_bytes); field(" load_ms=",s.load_ms);
    field(" config_us=",s.config_us); field(" samples=",s.timing.samples);
    field(" hw_cycles=",s.hardware_cycles); field(" hw_us=",s.hardware_us);
    field(" e2e_us=",s.timing.last_us); field(" mean_us=",s.timing.average_us);
    field(" min_us=",s.timing.samples?s.timing.min_us:0); field(" max_us=",s.timing.max_us);
    field(" fps_milli=",s.timing.fps_milli); field(" cpu_cycles_hi=",(uint32_t)(s.last_cpu_cycles>>32));
    field(" cpu_cycles_lo=",(uint32_t)s.last_cpu_cycles); field(" detections=",s.detections);
    field(" boxes=",s.boxes); field(" video_error=",s.video_error); field(" irq=",s.irq_count);
    field(" labels=",s.labels_enabled); field(" label_refreshes=",refreshes); field(" label_max_us=",maximum_us);
    console_puts("\r\n");
    console_unlock();
}
static void export_records(void)
{
    npu_status_t s; npu_snapshot(&s);
    console_lock();
    for (unsigned i=0;i<s.boxes && i<DETECTION_LABELS_MAX;++i) {
        const npu_detection_t *r=&s.records[i];
        field("NPU_DETECTION slot=",i); field(" class=",r->class_id);
        console_puts(" name="); console_puts(npu_class_name(r->class_id));
        field(" score_q16=",r->score); field(" percent=",npu_confidence_percent(r->score));
        field(" x0=",r->x0); field(" y0=",r->y0); field(" x1=",r->x1); field(" y1=",r->y1);
        console_puts("\r\n");
    }
    console_unlock();
}
static void clear_boxes(void)
{
    wr(0x700,1); wr(0x700,2);
    taskENTER_CRITICAL(); status.boxes=0; stop_pending=0; ++status.label_sequence; taskEXIT_CRITICAL();
}
static void fault(uint32_t code)
{
    clear_boxes();
    taskENTER_CRITICAL(); status.state=NPU_FAULT; status.continuous=0;
    status.last_error=code; ++status.sequence; taskEXIT_CRITICAL();
    npu_export_uart();
}
static void release_irq(void)
{
    taskENTER_CRITICAL();
    if (irq_claimed) { eoi_irq(); irq_claimed=0; }
    taskEXIT_CRITICAL();
}
static int configure(void)
{
    uint64_t begin=npu_cpu_cycles();
    if (rd(0)!=0x50313701u || rd(0x720)!=0x52353635u || rd(0x714)!=8u || (rd(0x80)&1u)) return 0;
    wr(0x80,1);
    for (unsigned i=0;i<NPU_PROGRAM_WORDS;++i) {
        wr(0x84,npu_program[i].opcode); wr(0x88,npu_program[i].data);
        if ((i&63u)==63u) vTaskDelay(1);
    }
    /* Repeat=2 with automatic release disabled holds after the first frame
       and asserts the existing frame interrupt. Stop at that hold before
       indexed result reads, which the endpoint permits only while idle. */
    wr(0x8c,2);
    if (rd(0x90)!=NPU_PROGRAM_WORDS || (rd(0x80)&2u)) return 0;
    taskENTER_CRITICAL(); status.config_us=npu_elapsed_us(npu_cpu_cycles()-begin);
    status.configured=1; status.state=NPU_READY; ++status.sequence; taskEXIT_CRITICAL();
    console_lock(); console_puts("NPU_R15_READY UART n=once l=loop x=stop s=report v=labels_toggle\r\n"); console_unlock();
    return 1;
}
static int clip(int32_t v,int32_t limit) { return v<0?0:v>limit?limit:v; }
static int collect_frame(void)
{
    uint32_t count=rd(0x680), shown=0, hw_cycles=rd(0x14)-rd(0x10);
    npu_detection_t records[DETECTION_LABELS_MAX];
    if (count>300u || !(rd(0x600)&2u)) return 0;
    wr(0x700,1);
    for (unsigned i=0;i<count && shown<8u;++i) {
        wr(0x650,i);
        int32_t x0=(int32_t)rd(0x684), y0=(int32_t)rd(0x688);
        int32_t x1=(int32_t)rd(0x68c), y1=(int32_t)rd(0x690);
        uint32_t class_score=rd(0x694);
        /* Bound before multiplication so malformed result data cannot cause
           signed overflow in software, even when FPGA reports bad geometry. */
        x0=clip(x0,640)*2; x1=clip(x1,640)*2;
        y0=clip(y0,500); y1=clip(y1,500);
        y0=clip((y0-140)*2,720); y1=clip((y1-140)*2,720);
        if (x1<=x0 || y1<=y0) continue;
        records[shown]=(npu_detection_t){(uint16_t)x0,(uint16_t)y0,(uint16_t)x1,(uint16_t)y1,
            (uint16_t)((class_score>>16)&255u),(uint16_t)class_score};
        if (!stop_pending) {
            wr(0x704,shown); wr(0x708,(uint32_t)y0<<16 | (uint32_t)x0);
            wr(0x70c,(uint32_t)y1<<16 | (uint32_t)x1); wr(0x710,1);
        }
        ++shown;
    }
    wr(0x700,2);
    uint64_t end=npu_cpu_cycles();
    wr(0x80,8);
    if (rd(4)&32u) wr(8,8);
    uint32_t video_frames=rd(0x724),video_error=rd(0x728);
    if (video_error) return 0;
    /* Stopping the sequencer exposes sticky op0/op1 IRQs from this frame.
       Results are already copied; retire the safe frame before EOI. */
    wr(8,16);
    uint32_t engine;
    unsigned polls=0;
    do { engine=rd(4); } while ((engine&7u) && ++polls<64u);
    if (engine&15u) return 0;
    taskENTER_CRITICAL();
    status.hardware_cycles=hw_cycles; status.hardware_us=hw_cycles/(R15_NPU_HZ/1000000u);
    status.detections=count; status.boxes=stop_pending?0u:shown; stop_pending=0;
    status.video_frames=video_frames;
    for (unsigned i=0;i<shown;++i) status.records[i]=records[i];
    ++status.label_sequence;
    status.video_error=video_error; status.last_cpu_cycles=end-frame_begin;
    npu_metrics_add(&status.timing,frame_begin,end); status.state=NPU_READY; ++status.sequence;
    taskEXIT_CRITICAL();
    release_irq();
    return 1;
}
void npu_service_task(void *argument)
{
    (void)argument; waiter=xTaskGetCurrentTaskHandle();
    for (;;) {
        if (status.weights_ready && !status.configured && status.state!=NPU_FAULT)
            if (!configure()) fault(0x100u);
        uint32_t request;
        taskENTER_CRITICAL(); request=commands; commands=0; taskEXIT_CRITICAL();
        if (request&8u) { npu_export_uart(); export_records(); }
        if (request&16u) {
            taskENTER_CRITICAL(); status.labels_enabled^=1u; ++status.label_sequence; taskEXIT_CRITICAL();
            npu_export_uart();
        }
        if (request&4u) {
            taskENTER_CRITICAL(); status.continuous=0; ++status.sequence; taskEXIT_CRITICAL();
            stop_pending=status.state==NPU_RUNNING;
            if (status.state!=NPU_RUNNING) clear_boxes();
            request&=~3u;
        }
        if ((request&3u) && !cpu_benchmark_active() && status.configured && status.state==NPU_READY) {
            taskENTER_CRITICAL();
            status.continuous=!!(request&2u);
            npu_metrics_reset(&status.timing,npu_cpu_cycles()); ++status.sequence;
            taskEXIT_CRITICAL();
        } else request&=~3u;
        if (status.state==NPU_READY && ((request&3u)||status.continuous) && !cpu_benchmark_active()) {
            if (!rd(0x724) || rd(0x728)) { fault(0x101u); continue; }
            frame_begin=npu_cpu_cycles();
            wr(0x80,2);
            taskENTER_CRITICAL(); status.state=NPU_RUNNING; ++status.sequence; taskEXIT_CRITICAL();
        }
        if (status.state==NPU_RUNNING) {
            uint32_t seq=rd(0x80),engine=rd(4);
            if ((seq&2u)||(engine&8u)) { fault(0x102u); continue; }
            if (npu_cpu_cycles()-frame_begin>(uint64_t)R15_CPU_HZ*3u) { fault(0x103u); continue; }
            if ((seq&5u)==5u) {
                wr(0x80,4);
                unsigned polls=0;
                do { seq=rd(0x80); } while ((seq&1u) && ++polls<64u);
                if (seq&3u) { fault(0x105u); continue; }
            }
            if (!(seq&1u)) {
                if (!collect_frame()) { fault(0x104u); continue; }
                if (!status.continuous || status.timing.samples%16u==0) npu_export_uart();
            }
        } else if (irq_claimed && !(rd(0x80)&3u) && !(rd(4)&14u)) {
            wr(0x80,8); if (rd(4)&32u) wr(8,8); release_irq();
        }
        (void)ulTaskNotifyTake(pdTRUE,1);
    }
}
