#include <stdint.h>

#ifndef BACKEND
#define BACKEND 0
#endif
#ifndef WORKLOAD
#define WORKLOAD 0
#endif

static void command(uint32_t n) { asm volatile("csrw dscratch,%0"::"r"(n):"memory"); }
static void text(const char *s) { while(*s) command(0x01000000u|(uint8_t)*s++); }
static void number(uint32_t n) { char b[10]; unsigned i=0; do { b[i++]='0'+n%10; n/=10; } while(n); while(i) command(0x01000000u|b[--i]); }
static void metric(const char *s,uint32_t n) { text(s); number(n); }
static uint32_t cycle(void) { uint32_t n; asm volatile("csrr %0,mcycle":"=r"(n)::"memory"); return n; }
static uint32_t instret(void) { uint32_t n; asm volatile("csrr %0,minstret":"=r"(n)::"memory"); return n; }
static void fail(void) { text("CONTROLLED_FAIL\n"); command(1); for(;;) {} }
static uint32_t word(const int8_t *p) { uint32_t n; asm volatile("lw %0,0(%1)":"=r"(n):"r"(p):"memory"); return n; }
static uint32_t pack4(int8_t a,int8_t b,int8_t c,int8_t d) {
    return (uint8_t)a|((uint32_t)(uint8_t)b<<8)|((uint32_t)(uint8_t)c<<16)|((uint32_t)(uint8_t)d<<24);
}

static inline int32_t packed_dot(uint32_t a,uint32_t b) {
#if BACKEND == 2
    int32_t r; asm volatile(".insn r 0x0b,0,0,%0,%1,%2":"=r"(r):"r"(a),"r"(b)); return r;
#else
    int32_t r=0;
    for(unsigned j=0;j<4;++j) r+=(int8_t)(a>>(8*j))*(int8_t)(b>>(8*j));
    return r;
#endif
}

static __attribute__((noinline)) int32_t dot(const int8_t *a,const int8_t *b,unsigned n) {
    asm volatile("":::"memory");
    int32_t sum=0;
#if BACKEND == 0
    for(unsigned i=0;i<n;++i) sum+=(int32_t)a[i]*b[i];
#else
    for(unsigned i=0;i<n;i+=4) sum+=packed_dot(word(a+i),word(b+i));
#endif
    return sum;
}

#if WORKLOAD == 2
#include "fc_fixture.h"
// TFLite/gemmlowp double rounding; this model's multiplier has negative shift.
static int32_t requantize(int32_t x) {
    int64_t ab=(int64_t)x*fc_quant[0];
    int32_t high=(int32_t)((ab+(ab>=0?(1ll<<30):(1-(1ll<<30))))/(1ll<<31));
    unsigned r=(unsigned)-fc_quant[1];
    int32_t mask=(1u<<r)-1;
    int32_t result=(high>>r)+((high&mask)>((mask>>1)+(high<0)))+14;
    return result < -128 ? -128 : result > 127 ? 127 : result;
}
#elif WORKLOAD == 3
static int8_t input[5*5*512] __attribute__((aligned(4)));
static int8_t weights[4*3*3*512] __attribute__((aligned(4)));
#elif WORKLOAD == 1
static int8_t input[100] __attribute__((aligned(4)));
static int8_t weights[12] __attribute__((aligned(4)));
#else
static int8_t input[64] __attribute__((aligned(4)));
static int8_t weights[64] __attribute__((aligned(4)));
#endif
static int32_t results[64];
static int32_t expected[64];

static void initialize(void) {
#if WORKLOAD != 2
    for(unsigned i=0;i<sizeof(input);++i) input[i]=(int8_t)((i*37+11)%256-128);
    for(unsigned i=0;i<sizeof(weights);++i) weights[i]=(int8_t)((i*17+3)%256-128);
#endif
#if WORKLOAD == 0
    for(unsigned i=0;i<64;++i) expected[0]+=(int32_t)input[i]*weights[i];
#elif WORKLOAD == 1
    for(unsigned y=0;y<8;++y) for(unsigned x=0;x<8;++x)
        for(unsigned ky=0;ky<3;++ky) for(unsigned kx=0;kx<3;++kx)
            expected[y*8+x]+=(int32_t)input[(y+ky)*10+x+kx]*weights[ky*3+kx];
#elif WORKLOAD == 2
    for(unsigned c=0;c<4;++c) expected[c]=fc_expected[c];
#else
    for(unsigned c=0;c<4;++c) for(unsigned ky=0;ky<3;++ky) for(unsigned kx=0;kx<3;++kx)
        for(unsigned i=0;i<512;++i)
            expected[c]+=(int32_t)input[((ky+1)*5+kx+1)*512+i]*weights[(c*9+ky*3+kx)*512+i];
#endif
}

static __attribute__((noinline)) void workload(void) {
#if WORKLOAD == 0
    for(unsigned r=0;r<16;++r) results[0]=dot(input,weights,64);
#elif WORKLOAD == 1
    for(unsigned r=0;r<16;++r) for(unsigned y=0;y<8;++y) for(unsigned x=0;x<8;++x) {
        asm volatile("":::"memory");
        int32_t sum=0;
#if BACKEND == 0
        for(unsigned ky=0;ky<3;++ky) for(unsigned kx=0;kx<3;++kx)
            sum+=(int32_t)input[(y+ky)*10+x+kx]*weights[ky*3+kx];
#else
        // Gather/pack cost is inside the timed region, including zero tail lanes.
        const int8_t *p=input+y*10+x;
        sum=packed_dot(pack4(p[0],p[1],p[2],p[10]),word(weights));
        sum+=packed_dot(pack4(p[11],p[12],p[20],p[21]),word(weights+4));
        sum+=packed_dot((uint8_t)p[22],word(weights+8)&255u);
#endif
        results[y*8+x]=sum;
    }
#elif WORKLOAD == 2
    for(unsigned c=0;c<4;++c) results[c]=requantize(fc_bias[c]+dot(fc_input,fc_weights+c*4000,4000));
#else
    for(unsigned c=0;c<4;++c) {
        int32_t sum=0;
        for(unsigned ky=0;ky<3;++ky) for(unsigned kx=0;kx<3;++kx)
            sum+=dot(input+((ky+1)*5+kx+1)*512,weights+(c*9+ky*3+kx)*512,512);
        results[c]=sum;
    }
#endif
}

int main(void) {
#if BACKEND == 2
    const uint32_t edge[]={0,0x80808080u,0x7f7f7f7fu,0xff01ff01u,0x80ff007fu};
    for(unsigned a=0;a<5;++a) for(unsigned b=0;b<5;++b) {
        int32_t ref=0;
        for(unsigned j=0;j<4;++j) ref+=(int8_t)(edge[a]>>(j*8))*(int8_t)(edge[b]>>(j*8));
        if(packed_dot(edge[a],edge[b])!=ref) fail();
    }
#endif
    initialize();
    command(0x02000000u);
    uint32_t c0=cycle(),r0=instret();
    workload();
    uint32_t r1=instret(),c1=cycle();
    command(0x03000000u);
    uint32_t checksum=0;
    for(unsigned i=0;i<64;++i) { if(results[i]!=expected[i]) fail(); checksum=checksum*31u+(uint32_t)results[i]; }
    metric("DOT4_METRICS workload=",WORKLOAD); metric(" backend=",BACKEND);
    metric(" cycles=",c1-c0); metric(" retired=",r1-r0); metric(" checksum=",checksum); text("\n");
    text("CONTROLLED_PASS\n"); command(0x04000000u); command(0); for(;;) {}
}
