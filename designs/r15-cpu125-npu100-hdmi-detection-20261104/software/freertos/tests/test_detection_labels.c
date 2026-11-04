#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define R15_LABELS_HOST_TEST 1
#include "../source/app/detection_labels.c"

static uint32_t video[3][VIDEO_WIDTH*VIDEO_HEIGHT/2u];
static unsigned publishes,rows_written;
static uint32_t original(unsigned bank,unsigned word)
{
    return UINT32_C(0x4080a0c0)^(bank<<24)^word*UINT32_C(0x10203);
}
volatile uint32_t *host_video_word(uint32_t address)
{
    assert(address>=VIDEO_CPU_BASE);
    unsigned offset=address-VIDEO_CPU_BASE,bank=offset/VIDEO_BANK_BYTES;
    offset%=VIDEO_BANK_BYTES;
    assert(bank<3u && offset<VIDEO_WIDTH*VIDEO_HEIGHT*2u);
    assert(!(offset&63u));
    assert((offset/(VIDEO_WIDTH*2u))&1u);
    ++rows_written;
    return &video[bank][offset/4u];
}
void host_video_publish(void) { ++publishes; }
void npu_snapshot(npu_status_t *out) { memset(out,0,sizeof(*out)); }
void benchmark_snapshot(benchmark_status_t *out) { memset(out,0,sizeof(*out)); }
uint64_t npu_cpu_cycles(void) { return 0; }
void vTaskDelay(TickType_t ticks) { (void)ticks; }

static void initialize(void)
{
    for(unsigned bank=0;bank<3u;++bank)
        for(unsigned i=0;i<VIDEO_WIDTH*VIDEO_HEIGHT/2u;++i)
            video[bank][i]=original(bank,i);
    publishes=rows_written=0;
}
static void check_even_rows(void)
{
    for(unsigned bank=0;bank<3u;++bank)
        for(unsigned y=0;y<VIDEO_HEIGHT;y+=2u)
            for(unsigned x=0;x<VIDEO_WIDTH/2u;++x) {
                unsigned i=y*(VIDEO_WIDTH/2u)+x;
                assert(video[bank][i]==original(bank,i));
            }
}
static void check_no_outside_changes(void)
{
    for(unsigned bank=0;bank<3u;++bank)
        for(unsigned y=0;y<VIDEO_HEIGHT;++y)
            for(unsigned x=0;x<VIDEO_WIDTH;x+=2u) {
                int touched=0;
                for(unsigned n=0;n<label_count;++n)
                    if((y&1u) && y>labels[n].y && y<labels[n].y+LABEL_HEIGHT &&
                        x>=labels[n].x && x<labels[n].x+labels[n].width) touched=1;
                unsigned i=(y*VIDEO_WIDTH+x)/2u;
                if(!touched) assert(video[bank][i]==original(bank,i));
            }
}
static void screenshot(const char *filename)
{
    FILE *out=fopen(filename,"wb"); assert(out);
    fprintf(out,"P6\n1280 720\n255\n");
    for(unsigned y=0;y<VIDEO_HEIGHT;++y)
        for(unsigned x=0;x<VIDEO_WIDTH;++x) {
            uint32_t word=video[0][(y*VIDEO_WIDTH+x)/2u];
            uint16_t pixel=(uint16_t)(word>>((x&1u)*16u));
            fputc((pixel&31u)*255u/31u,out);
            fputc(((pixel>>5)&63u)*255u/63u,out);
            fputc(((pixel>>11)&31u)*255u/31u,out);
        }
    assert(!fclose(out));
}
int main(int argc,char **argv)
{
    assert(argc==2);
    assert(!strcmp(npu_class_name(0),"person"));
    assert(!strcmp(npu_class_name(24),"backpack"));
    assert(!strcmp(npu_class_name(56),"chair"));
    assert(!strcmp(npu_class_name(255),"unknown"));
    assert(npu_confidence_percent(0)==0 && npu_confidence_percent(32768)==50 &&
           npu_confidence_percent(65535)==100 && npu_confidence_percent(26214)==40);
    for(unsigned id=0;id<80u;++id) {
        char buffer[24]; unsigned length=format_label(buffer,id,65535);
        assert(length<sizeof(buffer) && length*16u<=LABEL_WIDTH);
        assert(!strcmp(buffer+length-5u," 100%"));
    }
    npu_detection_t records[8]={
        {200,180,500,700,0,57016},{220,180,600,700,56,47841},
        {0,0,40,50,24,32768},{1279,719,1280,720,35,65535},
        {640,50,1000,200,255,0},{200,180,500,700,0,65535},
        {220,180,500,700,13,45000},{65535,65535,65535,65535,79,60000}
    };
    prepare_labels(records,8); assert(label_count==8u);
    assert(!strcmp(labels[0].text,"person 87%"));
    assert(!strcmp(labels[1].text,"chair 73%"));
    assert(!strcmp(labels[2].text,"backpack 50%"));
    for(unsigned n=0;n<8u;++n) {
        assert(!(labels[n].x&31u) && !(labels[n].y&1u));
        assert(labels[n].x+labels[n].width<=VIDEO_WIDTH);
        assert(labels[n].y+LABEL_HEIGHT<=VIDEO_HEIGHT);
        assert(!overlaps(labels[n].x,labels[n].y,labels[n].width,n));
    }
    initialize(); for(unsigned bank=0;bank<3u;++bank) render_bank(bank);
    assert(publishes==3u && rows_written==8u*16u*3u);
    check_even_rows(); check_no_outside_changes(); screenshot(argv[1]);
    unsigned saved=rows_written; render_bank(3); assert(rows_written==saved);
    /* A new frame with no detections must stop all video writes. */
    prepare_labels(records,0); initialize(); render_bank(0);
    assert(!rows_written && !publishes); check_even_rows(); check_no_outside_changes();
    /* Exercise all label lengths, corners and overlapping placements. */
    for(unsigned id=0;id<80u;++id) {
        for(unsigned n=0;n<8u;++n) records[n]=(npu_detection_t){
            (uint16_t)(id*37u%1280u),(uint16_t)(id*19u%720u),1280,720,(uint16_t)id,65535};
        prepare_labels(records,8); initialize();
        for(unsigned bank=0;bank<3u;++bank) render_bank(bank);
        check_even_rows();
    }
    puts("PASS real_label_renderer COCO80 Q16_percent edges overlaps cacheline_bounds all_three_banks zero_writes_to_NPU_input_rows empty_results");
    return 0;
}
