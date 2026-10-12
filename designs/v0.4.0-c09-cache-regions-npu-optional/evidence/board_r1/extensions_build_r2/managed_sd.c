/* Independent read-only SD / disposable DDR board diagnostics for P7F19. */
#include <stdint.h>
#include "console.h"
#include "sdio.h"
#include "soc.h"
#include "soc_dma_buffer.h"
#ifndef BOARD_MODE
#define BOARD_MODE 0
#endif
#define POLLS UINT32_C(10000000)
#define SHARED UINT32_C(0x90010000)
#define CACHED UINT32_C(0x94010000)
#define DMA_BASE UINT32_C(0x98020000)
static uint32_t reference[9*128];
static uint32_t reference_again[9*128];
static void hex(const char *s,uint32_t v) { console_puts(s); console_puthex32(v); }
static void sd_status(void) {
    hex("SD_STATUS=",sdio_status());hex(" CARD=",sdio_card_status());
    hex(" DATA=",sdio_data_status());hex(" TYPE=",sdio_card_type());
    hex(" DMA=",SOC_SD_DMA_STATUS);console_puts("\r\n");
}
static void fail(const char *stage,uint32_t index,uint32_t want,uint32_t got) {
    console_puts("BOARD_TEST_FAIL stage=");console_puts(stage);
    hex(" index=",index);hex(" expected=",want);hex(" actual=",got);console_puts("\r\n");
    for(;;) { }
}
static uint32_t pattern(uint32_t i,uint32_t phase) {
    if(phase==0)return UINT32_C(0x13579bdf) ^ (i*UINT32_C(0x9e3779b9));
    if(phase==1)return ~(UINT32_C(0x13579bdf) ^ (i*UINT32_C(0x9e3779b9)));
    if(phase==2)return 0;
    return UINT32_MAX;
}
static uint32_t checksum(const uint32_t *p,uint32_t n) {
    uint32_t h=UINT32_C(2166136261),i;
    for(i=0;i<n;i++)h=(h^p[i])*UINT32_C(16777619);
    return h;
}
static void cpu_ddr(uint32_t addr,uint32_t words,const char *name) {
    volatile uint32_t *p=(volatile uint32_t *)(uintptr_t)addr;
    uint32_t phase,i,v,w;
    for(phase=0;phase<4;phase++) {
        console_puts(name);hex(" WRITE phase=",phase);console_puts("\r\n");
        for(i=0;i<words;i++)p[i]=pattern(i,phase);
        __asm__ volatile("fence rw,rw" ::: "memory");
        console_puts(name);hex(" READ phase=",phase);console_puts("\r\n");
        for(i=0;i<words;i++) {
            v=p[i];w=pattern(i,phase);
            if(v!=w)fail(name,i,w,v);
        }
    }
    console_puts(name);console_puts("_PASS\r\n");
}
static void sd_prepare(void) {
    int result;
    sd_status();result=sdio_init(POLLS);sd_status();
    if(result!=SDIO_OK)fail("SD_INIT",0,SDIO_OK,(uint32_t)result);
    console_puts("SD_INIT_PASS\r\n");
}
static void sd_read_only(void) {
    int result;uint32_t i;
    sd_prepare();console_puts("SD_FIFO_READ_BEGIN sectors=00000009\r\n");
    result=sdio_read(0,9,(uint8_t*)reference,POLLS);
    if(result!=SDIO_OK){sd_status();fail("SD_FIFO_READ",0,0,(uint32_t)result);}
    result=sdio_read(0,9,(uint8_t*)reference_again,POLLS);
    if(result!=SDIO_OK){sd_status();fail("SD_FIFO_REREAD",0,0,(uint32_t)result);}
    for(i=0;i<9*128;i++)if(reference[i]!=reference_again[i])fail("SD_FIFO_REPEAT",i,reference[i],reference_again[i]);
    hex("SD_FIFO_CHECKSUM=",checksum(reference,9*128));
    hex(" WORD0=",reference[0]);console_puts("\r\nSD_FIFO_READ_PASS\r\n");
}
static void sd_dma(uint32_t sectors,uint32_t offset) {
    uint32_t n=sectors*128,i,v,base=DMA_BASE+offset;
    volatile uint32_t *p=(volatile uint32_t *)(uintptr_t)base;
    volatile uint32_t *guards=(volatile uint32_t *)(uintptr_t)DMA_BASE;
    int result;
    sd_prepare();hex("SD_DMA_SECTORS=",sectors);hex(" DEST=",base);console_puts("\r\n");
    result=sdio_read(0,sectors,(uint8_t*)reference,POLLS);
    if(result!=SDIO_OK){sd_status();fail("SD_DMA_REFERENCE",0,0,(uint32_t)result);}
    hex("SD_REFERENCE_CHECKSUM=",checksum(reference,n));console_puts("\r\n");
    /* Initialize all surrounding words and poison every payload word so stale
       or zero-filled DDR can never satisfy the DMA payload comparison. */
    for(i=0;i<n+16;i++)guards[i]=UINT32_C(0x6ac35f90)^i;
    for(i=0;i<n;i++)p[i]=~reference[i];
    __asm__ volatile("fence rw,rw" ::: "memory");
    struct soc_dma_buffer buffer;
    uint32_t bytes=(n*4+offset+64+31)&~31u;
    if(soc_dma_buffer_init(&buffer,DMA_BASE,bytes) ||
       soc_dma_buffer_release(&buffer,SOC_DMA_FROM_DEVICE))fail("DMA_RELEASE",0,0,1);
    console_puts("SD_DMA_BEGIN\r\n");
    result=sdio_read_to_ddr(0,sectors,base,POLLS);
    sd_status();
    if(result!=SDIO_OK)fail("SD_DMA_COMPLETION",0,0,(uint32_t)result);
    if(soc_dma_buffer_acquire(&buffer,1))fail("DMA_ACQUIRE",0,0,1);
    __asm__ volatile("fence rw,rw" ::: "memory");
    for(i=0;i<n;i++){v=p[i];if(v!=reference[i])fail("SD_DMA_PAYLOAD",i,reference[i],v);}
    for(i=0;i<offset/4;i++)if(guards[i]!=(UINT32_C(0x6ac35f90)^i))fail("SD_DMA_PREFIX_GUARD",i,UINT32_C(0x6ac35f90)^i,guards[i]);
    for(i=offset/4+n;i<n+16;i++)if(guards[i]!=(UINT32_C(0x6ac35f90)^i))fail("SD_DMA_SUFFIX_GUARD",i,UINT32_C(0x6ac35f90)^i,guards[i]);
    hex("SD_DMA_VERIFIED_WORDS=",n);console_puts("\r\nSD_DMA_COMPARE_PASS\r\n");
}
int main(void) {
    uint32_t i;
    console_puts("P7F19_BOARD_IO_V1 mode=");console_puthex32(BOARD_MODE);console_puts("\r\n");
    if(BOARD_MODE==0) {
        for(i=1;i<=5;i++){hex("UART_HEARTBEAT=",i);console_puts("\r\n");console_delay();}
        console_puts("UART_SMOKE_PASS\r\n");
    } else if(BOARD_MODE==1)cpu_ddr(SHARED,1024,"CPU_DDR_UNCACHED");
    else if(BOARD_MODE==2)cpu_ddr(CACHED,16384,"CPU_DDR_UNCACHED_64K");
    else if(BOARD_MODE==3)sd_read_only();
    else if(BOARD_MODE==4)sd_dma(1,0);
    else if(BOARD_MODE==5)sd_dma(8,4);
    else if(BOARD_MODE==6)sd_dma(9,28);
    else fail("BAD_MODE",0,6,BOARD_MODE);
    console_puts("BOARD_TEST_PASS mode=");console_puthex32(BOARD_MODE);console_puts("\r\n");
    for(;;){}
}
