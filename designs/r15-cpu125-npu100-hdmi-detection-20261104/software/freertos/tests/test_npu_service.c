#include <assert.h>
#include <setjmp.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define R15_SERVICE_HOST_TEST 1
#define R15_LABELS_HOST_TEST 1
#include "../source/app/npu_service.c"
#include "../source/app/detection_labels.c"

static uint64_t clock_cycles,engine_begin;
static uint32_t registers[0x800/4],upload_index,uploaded_opcode,record_index;
static unsigned commits,starts,stops,claims,eois,steps,scenario,phase;
static unsigned boxes_written;
static unsigned benchmark_state,idle_checks;
static jmp_buf finished;
static const int32_t coordinates[4][4]={{100,200,200,300},{-20,100,30,160},{700,200,800,300},{10,-100,20,120}};
uint64_t host_cpu_cycles(void) { return clock_cycles; }
uint32_t host_npu_read(uint32_t offset)
{
    clock_cycles+=100;
    if (offset>=0x684 && offset<=0x690)
        return (uint32_t)coordinates[record_index][(offset-0x684)/4];
    if (offset==0x694) {
        assert(!(registers[0x80/4]&1u));
        return (record_index==1?56u<<16:0u)|(record_index==1?50000u:60000u);
    }
    return registers[offset/4];
}
void host_npu_write(uint32_t offset,uint32_t value)
{
    clock_cycles+=100;
    /* Same endpoint ownership rule as the frozen RTL. */
    if ((registers[0x80/4]&1u) && offset<0x700 && (offset<0x80 || offset>=0xa0))
        assert(!"Illegal non-sequencer write while hardware busy");
    if (offset==0x84) uploaded_opcode=value;
    if (offset==0x88) {
        assert(upload_index<NPU_PROGRAM_WORDS);
        assert(npu_program[upload_index].opcode==uploaded_opcode && npu_program[upload_index].data==value);
        registers[0x90/4]=++upload_index; return;
    }
    if (offset==0x80) {
        if (value==1) { upload_index=0; registers[0x90/4]=0; registers[offset/4]=0; }
        if (value==2) {
            assert(registers[0x8c/4]==2 && upload_index==NPU_PROGRAM_WORDS);
            registers[offset/4]=1; registers[0x600/4]=0; engine_begin=clock_cycles; ++starts;
        }
        if (value==4) {
            assert((registers[offset/4]&5u)==5u); ++stops;
            if (scenario!=2) registers[offset/4]=4;
        }
        if (value==8) registers[offset/4]&=~4u;
        return;
    }
    if (offset==0x650) { assert(value<4); record_index=value; }
    if (offset==8 && value==16) {
        assert(!(registers[0x80/4]&1u) && (registers[4/4]&16u));
        registers[4/4]=0; return;
    }
    if (offset==0x700 && value==2) ++commits;
    if (offset==0x710) ++boxes_written;
    registers[offset/4]=value;
}
void host_irq_claim(void) { ++claims; }
void host_irq_eoi(void) {
    assert(!(registers[4/4]&6u));
    ++eois;
}
void console_lock(void) {}
void console_unlock(void) {}
void console_puts(const char *s) { (void)s; }
void console_puthex32(uint32_t v) { (void)v; }
volatile uint32_t *host_video_word(uint32_t address) { (void)address; assert(!"Renderer must stay outside NPU service"); return 0; }
void host_video_publish(void) { assert(!"Renderer must stay outside NPU service"); }
void benchmark_snapshot(benchmark_status_t *s) { memset(s,0,sizeof(*s)); s->state=benchmark_state; }
void vTaskDelay(TickType_t ticks) { clock_cycles+=(uint64_t)ticks*125000u; }
TaskHandle_t xTaskGetCurrentTaskHandle(void) { return (void *)1; }
void xTaskNotifyGive(TaskHandle_t task) { assert(task); }
void vTaskNotifyGiveFromISR(TaskHandle_t task,BaseType_t *higher) { assert(task); *higher=pdTRUE; }
uint32_t ulTaskNotifyTake(BaseType_t clear,TickType_t ticks)
{
    (void)clear; assert(ticks==1); assert(++steps<1000);
    clock_cycles+=125000;
    if (!phase && status.configured) { assert(npu_request(scenario>=4?2:1)); phase=1; }
    if (scenario==4 && phase==1 && status.state==NPU_RUNNING) {
        benchmark_state=BENCH_QUEUED;
        assert(!npu_request(1) && !npu_request(2));
        assert(npu_request(0)); phase=2;
    }
    if (registers[0x80/4]&1u) {
        assert(!npu_storage_begin());
        assert(npu_is_active());
        assert(!npu_request(1));
        if (scenario==1) registers[4/4]|=8u;
        if (clock_cycles-engine_begin>=7287913ull && !(registers[0x80/4]&4u)) {
            registers[0x80/4]=5; registers[0x600/4]=2;
            registers[4/4]=23;
            registers[0x10/4]=1000; registers[0x14/4]=5831330;
            registers[0x680/4]=4;
            if (scenario==3) registers[0x728/4]=1;
            BaseType_t wake=pdFALSE; npu_irq_from_isr(&wake); assert(wake==pdTRUE);
        }
    }
    if (scenario>=1 && scenario<=3 && status.state==NPU_FAULT) longjmp(finished,1);
    if (scenario==4 && phase==2 && status.state==NPU_READY) {
        assert(status.timing.samples==1 && !status.continuous && !npu_is_active());
        assert(!status.boxes && !boxes_written && !stop_pending);
        longjmp(finished,1);
    }
    if (scenario==5 && phase==1 && status.timing.samples==1) {
        benchmark_state=BENCH_QUEUED; phase=2;
    }
    if (scenario==5 && phase==2) {
        assert(status.state==NPU_READY && starts==1);
        if (++idle_checks>=3) { assert(npu_request(0)); phase=3; }
    } else if (scenario==5 && phase==3 && !status.continuous) longjmp(finished,1);
    if (!scenario && phase==1 && status.timing.samples==1) {
        assert(status.boxes==2 && status.hardware_cycles==5830330 && status.hardware_us==58303);
        assert(status.records[0].class_id==0 && status.records[0].score==60000);
        assert(status.records[0].x0==200 && status.records[0].y0==120 && status.records[0].x1==400 && status.records[0].y1==320);
        assert(status.records[1].class_id==56 && status.records[1].score==50000);
        assert(status.records[1].x0==0 && status.records[1].y0==0 && status.records[1].x1==60 && status.records[1].y1==40);
        assert(status.timing.last_us>=status.hardware_us && !irq_claimed);
        assert(npu_request(2)); phase=2;
    } else if (!scenario && phase==2 && status.timing.samples==3) {
        assert(npu_request(0)); phase=3;
    } else if (!scenario && phase==3 && !status.continuous) longjmp(finished,1);
    return 0;
}
int main(void)
{
    for (scenario=0;scenario<6;++scenario) {
        memset(registers,0,sizeof(registers));
        registers[0]=0x50313701; registers[0x720/4]=0x52353635; registers[0x714/4]=8;
        registers[0x724/4]=123;
        status=(npu_status_t){.state=NPU_LOADING,.weights_ready=1,.labels_enabled=1};
        commands=irq_claimed=irq_count=stop_pending=boxes_written=0;
        phase=steps=benchmark_state=idle_checks=0; clock_cycles=0xfffff000ull;
        starts=stops=commits=claims=eois=0;
        if (!setjmp(finished)) npu_service_task(0);
        if (!scenario) {
            assert(starts==4 && stops==4 && claims==4 && eois==4 && commits==5);
            assert(upload_index==882 && status.timing.samples==3 && status.state==NPU_READY);
            puts("PASS actual_NPU_service exact_882_upload single continuous stop IRQ result_idle_gate overlay stats");
        } else if (scenario<=3) {
            assert(status.state==NPU_FAULT && !status.continuous && !status.timing.samples);
            assert(status.last_error==(scenario==1?0x102u:scenario==2?0x105u:0x104u));
            puts("PASS actual_NPU_service hardware_error_stop_timeout_video_error excludes_invalid_samples");
        } else {
            assert(starts==1 && stops==1 && claims==1 && eois==1);
            assert(status.state==NPU_READY && !status.continuous && status.timing.samples==1);
            assert(!status.boxes && !stop_pending);
            puts("PASS actual_NPU_service CPU_benchmark_queued drains_current_frame no_continuous_restart IRQ_retired stopped_overlay_empty no_final_frame_republish");
        }
    }
    return 0;
}
