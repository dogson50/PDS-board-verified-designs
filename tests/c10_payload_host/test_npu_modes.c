#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "npu_service.h"
#include "graph74.h"
#include "c10_payload.h"

static unsigned op, record, ticks, starts, payload_calls, completions;
static int variant, error_case;
uint32_t mock_irq;
static uint32_t products(unsigned index) {
    const unsigned *p=p125_graph74[index];
    return p[P125_KIND]==1 ? p[P125_H]*p[P125_W]*p[P125_CIN]*p[P125_COUT]*p[P125_K]*p[P125_K] : 0;
}
uint32_t host_read(uint32_t offset) {
    static const uint32_t golden[4][6] = {
        {200,271,267,444,57723,7294},{260,273,300,424,42687,7217},
        {194,216,455,384,366520,8210},{410,281,455,429,34813,7347}};
    if(offset==0) return 0x50313700;
    if(offset==4) return error_case==2 ? 8 : error_case==3 ? 0 : 0x76;
    if(offset==0x00c) return ticks+=(error_case==3 ? 50000001u : 100u);
    if(offset==0x018) return products(0);
    if(offset==0x01c) return products(1);
    if(offset==0x020) return 1024;
    if(offset==0x030) return op;
    if(offset==0x034) return products(op);
    if(offset==0x038 || offset==0x010) return 0;
    if(offset==0x014) return 123456;
    if(offset==0x024) return 76488704;
    if(offset==0x028) return 1;
    if(offset==0x600) return 2;
    if(offset==0x604) return 8400;
    if(offset==0x674 || offset==0x678) return variant ? 9 : 28;
    if(offset==0x67c) return variant ? 1234 : 579111;
    if(offset==0x680) return variant ? 2 : 4;
    if(offset==0x69c) return 41;
    if(offset==0x6a0) return variant ? 8765 : 1797171503;
    if(offset>=0x684 && offset<=0x698) {
        unsigned word=(offset-0x684)/4;
        return variant ? (word==4 ? 0x0007a123 : 1000+record*100+word) : golden[record][word];
    }
    fprintf(stderr,"unexpected MMIO read %x\n",offset); exit(2);
}
void host_write(uint32_t offset,uint32_t value) {
    if(offset==8 && value==1) ++starts;
    if(offset==0x02c) op=value;
    if(offset==0x650) record=value;
    if(offset==0x0f0 && (value==0x600dcafe || value==0x600d1fce)) ++completions;
}
int c10_payload_self_check(void) {return 0;}
int c10_payload_load_file(const char *path,uint32_t offset,uint32_t bytes,uint32_t crc) {
    ++payload_calls;
    if(strcmp(path,"C10/MODEL.BIN") || offset!=0x02800000 || bytes!=72378368 || crc!=0xecb31740) exit(2);
    return error_case==1 ? C10_PAYLOAD_CRC_ERROR : 0;
}
void console_puts(const char *s) {(void)s;}
void console_puthex32(uint32_t n) {(void)n;}
void console_lock(void) {}
void console_unlock(void) {}
void vTaskDelay(unsigned n) {(void)n;}
void vTaskDelete(void *n) {(void)n;}
int main(int argc,char **argv) {
    struct c10_result result;
    int rc,failed=0;
    if(argc!=2) return 2;
    error_case=atoi(argv[1]); variant=error_case==4 || error_case==5;
    soc_npu_init();
    /* Loading is mandatory: no MMIO start is permitted before CRC READY. */
    if(soc_npu_execute(INFERENCE_RUN,&result)!=-1 || starts) return 3;
    soc_npu_load_payload();
    rc=soc_npu_execute(error_case==5 || error_case==0 ? GOLDEN_TEST : INFERENCE_RUN,&result);
    if(error_case==1) failed=rc!=-1 || starts!=0 || payload_calls!=1;
    else if(error_case==2 || error_case==3 || error_case==5) failed=rc!=-2 || completions!=0;
    else {
        failed=rc!=0 || starts!=1 || completions!=1 || payload_calls!=1 || result.count!=(variant?2u:4u);
        if(variant) failed|=result.detections[1].x1!=1100 || result.detections[1].class_id!=7 || result.detections[1].score_q16!=0xa123;
        failed|=soc_npu_execute(INFERENCE_RUN,&result)!=-1 || starts!=1;
    }
    printf("C10_SERVICE_UNIT case=%d status=%s starts=%u completed=%u payload=%u\n",error_case,failed?"FAIL":"PASS",starts,completions,payload_calls);
    return failed;
}
