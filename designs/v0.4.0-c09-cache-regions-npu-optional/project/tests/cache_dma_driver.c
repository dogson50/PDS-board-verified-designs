#include "soc_dma_buffer.h"
#define NPU ((volatile uint32_t *)0x10003000u)
#define RESULT (*(volatile uint32_t *)0x1000u)
#define DETAIL (*(volatile uint32_t *)0x1004u)
static void report(uint32_t result,uint32_t detail) {
    DETAIL=detail; RESULT=result; soc_cache_clean_line(0x1000); soc_memory_fence();
}
static void fail(uint32_t code) { report(0xbad00001u,code); for(;;){} }
static void wr(uint32_t off,uint32_t v) { NPU[off/4]=v; }
static uint32_t rd(uint32_t off) { return NPU[off/4]; }
static void boot_tests(void) {
    volatile uint32_t *p[3]={(volatile uint32_t *)0x5000,(volatile uint32_t *)0x7000,(volatile uint32_t *)0x9000};
    for(unsigned j=0;j<3;j++)for(unsigned i=0;i<8;i++)p[j][i]=0x12340000u+j*256+i;
    ((volatile uint8_t *)p[0])[1]=0x8a;
    ((volatile uint16_t *)p[1])[1]=0xcafe;
    for(unsigned j=0;j<3;j++) { soc_cache_clean_line((uintptr_t)p[j]);soc_cache_invalidate_line((uintptr_t)p[j]); }
    if(p[0][0]!=0x12348a00u||p[1][0]!=0xcafe0100u||p[2][7]!=0x12340207u)fail(0x10);
    volatile uint32_t *code=(volatile uint32_t *)0xd000;
    for(unsigned v=3;v<=7;v+=4) {
        code[0]=(v<<20)|0x00000513u;code[1]=0x00008067u;
        soc_cache_clean_line((uintptr_t)code);soc_memory_fence();
        __asm__ volatile("fence.i" ::: "memory");
        if(((unsigned (*)(void))code)()!=v)fail(0x20|v);
    }
}
int main(void) {
    report(0,0);boot_tests();
    if(rd(0)!=0x4e505532u)fail(1);
    struct soc_dma_buffer src,dst,bad;
    if(soc_dma_buffer_init(&bad,0x98000001u,32)!=-1 ||
       soc_dma_buffer_init(&bad,0x10003000u,32)!=-1 ||
       soc_dma_buffer_init(&bad,0x9bffffe0u,64)!=-1)fail(2);
    if(soc_dma_buffer_init(&src,0x98001000u,32)||soc_dma_buffer_init(&dst,0x98002000u,640))fail(3);
    volatile uint8_t *s=(volatile uint8_t *)(src.base+8), *d=(volatile uint8_t *)(dst.base+40);
    for(unsigned shape=0;shape<3;shape++) {
        unsigned channels=shape==0?1:shape==1?8:16;
        for(unsigned i=0;i<16;i++)s[i]=(uint8_t)(0x81+i*7+shape);
        for(unsigned i=0;i<160;i++)((volatile uint32_t *)dst.base)[i]=0x5a5a5a5au;
        if(soc_dma_buffer_release(&src,SOC_DMA_TO_DEVICE)||soc_dma_buffer_release(&dst,SOC_DMA_FROM_DEVICE))fail(4);
        if(soc_dma_buffer_release(&src,SOC_DMA_TO_DEVICE)!=-1 || soc_dma_buffer_acquire(&dst,0)!=-1)fail(5);
        wr(0x204,0x08001008);wr(0x208,0x08002028);wr(0x20c,16);
        wr(0x214,channels);wr(0x218,3);soc_memory_fence();wr(0x200,1);
        unsigned timeout=100000;uint32_t state;
        do {state=rd(0x200);if(state&28)fail(0x100|state);if(--timeout==0)fail(0x200);}while(!(state&2));
        /* Completion is the endpoint's fenced status, not command acceptance. */
        if(soc_dma_buffer_acquire(&src,1)||soc_dma_buffer_acquire(&dst,1))fail(6);
        wr(0x200,2);
        for(unsigned i=0;i<channels*16;i++) {
            uint8_t expected=(i%16==0)?(uint8_t)(0x81+(i/16)*7+shape):0;
            if(d[i]!=expected)fail(0x10000u|shape*4096+i);
        }
        if(d[-1]!=0x5a||d[channels*16]!=0x5a)fail(0x30000u|shape);
    }
    /* The original uncached shared region remains usable alongside owned buffers. */
    volatile uint32_t *u=(volatile uint32_t *)0x90020000u;
    for(unsigned i=0;i<32;i++)u[i]=0xabc00000u+i;
    for(unsigned i=0;i<32;i++)if(u[i]!=0xabc00000u+i)fail(0x40000u|i);
    report(0x600d600du,0x00050003u);for(;;){}
}
