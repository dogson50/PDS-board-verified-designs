#define _CRT_SECURE_NO_WARNINGS
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>
#include "ff.h"
#include "sdio.h"
#include "sd_model.h"
#include "model_identity.h"

static FILE *image;
static uint8_t *ddr;
static uint32_t dma_bytes,dma_calls,cpu_calls;
static int fail_dma;
uint32_t sdio_card_type(void) { return SDIO_CARD_SDHC_V2; }
int sdio_init(uint32_t polls) { (void)polls; return SDIO_OK; }
int sdio_read(uint32_t lba,uint32_t count,uint8_t *dest,uint32_t polls)
{
    (void)polls; ++cpu_calls;
    assert(count>0 && count<=255);
    assert((uintptr_t)dest<0x90000000u || (uintptr_t)dest>0x9fffffffu);
    if (fseek(image,(long)lba*512,SEEK_SET)) return SDIO_ERROR;
    return fread(dest,512,count,image)==count?SDIO_OK:SDIO_ERROR;
}
int sdio_read_to_ddr(uint32_t lba,uint32_t count,uint32_t dest,uint32_t polls)
{
    (void)polls; ++dma_calls;
    assert(count>0 && count<=8 && !(dest&511u));
    assert(dest>=0x94000000u && dest<=0x96e00000u-count*512);
    if (fail_dma && dma_calls==3) return SDIO_ERROR;
    if (fseek(image,(long)lba*512,SEEK_SET)) return SDIO_ERROR;
    if (fread(ddr+dest-0x94000000u,512,count,image)!=count) return SDIO_ERROR;
    dma_bytes+=count*512;
    return SDIO_OK;
}
void sd_model_progress(uint32_t completed,uint32_t total)
{
    assert(completed<=total && total==MODEL_DATA_BYTES);
}
static unsigned nibble(char c)
{
    return c>='0'&&c<='9'?(unsigned)(c-'0'):(unsigned)((c|32)-'a'+10);
}
int main(int argc,char **argv)
{
    SetErrorMode(SEM_FAILCRITICALERRORS|SEM_NOGPFAULTERRORBOX);
    assert(argc==4);
    image=fopen(argv[1],"rb"); assert(image);
    void *protected=VirtualAlloc((void *)(uintptr_t)0x90000000u,0x10000000u,MEM_RESERVE,PAGE_NOACCESS);
    assert(protected==(void *)(uintptr_t)0x90000000u);
    ddr=malloc(0x02e00000u); assert(ddr); memset(ddr,0xa5,0x02e00000u);
    FATFS fs; assert(f_mount(&fs,"",1)==FR_OK);
    if (!strcmp(argv[3],"partial")) {
        FIL f; UINT got;
        assert(f_open(&f,"SYSTEM/MODELS/YOLOV8N/WEIGHTS.BIN",FA_READ)==FR_OK);
        /* Real FatFs must attempt a CPU copy here and hit PAGE_NOACCESS.
           This fault is the negative control for our full-sector solution. */
        (void)f_read(&f,(void *)(uintptr_t)0x94000000u,511,&got);
        abort();
    }
    fail_dma=!strcmp(argv[3],"dma_fail");
    uint32_t loaded=0;
    int result=sd_model_load(&loaded);
    if (!strcmp(argv[3],"pass")) {
        assert(result==0 && loaded==MODEL_DATA_BYTES && dma_bytes==loaded);
        FILE *source=fopen(argv[2],"r"); assert(source);
        unsigned address,words=0; char value[40];
        while (fscanf(source,"%x %32s",&address,value)==2) {
            for (unsigned i=0;i<16;++i) {
                uint8_t expected=(uint8_t)(nibble(value[30-2*i])*16+nibble(value[31-2*i]));
                assert(ddr[address-0x04000000u+i]==expected);
            }
            ++words;
        }
        fclose(source); assert(words==356649u);
        printf("PASS actual_readonly_FatFs protected_CPU_window words=%u bytes=%u dma_calls=%u cpu_reads=%u\n",words,loaded,dma_calls,cpu_calls);
    } else if (fail_dma) {
        assert(result==3 && loaded<MODEL_DATA_BYTES && dma_calls==3);
        printf("PASS rejected_DMA_failure code=%d partial_bytes=%u\n",result,loaded);
    } else {
        assert(result!=0 && !loaded && !dma_bytes);
        printf("PASS rejected_corruption_before_DMA code=%d\n",result);
    }
    fclose(image); free(ddr); VirtualFree(protected,0,MEM_RELEASE); return 0;
}
