/* Single real graph with host-streamed learned weights, never output preload. */
#define main unused_snapshot_main
#include "video_diag_snapshot.c"
#undef main
#include "full74_config.h"

static uint32_t crc_word(uint32_t crc,uint32_t value) {
 for(unsigned b=0;b<4;++b) {
  crc^=value&255u;value>>=8;
  for(unsigned n=0;n<8;++n)crc=(crc>>1)^((0u-(crc&1u))&0xedb88320u);
 }
 return crc;
}
#ifndef FULL74_LIVE
static uint32_t region_crc(uint32_t offset,unsigned bytes) {
 volatile const uint32_t *p=(volatile const uint32_t *)(0x90000000u+offset);
 uint32_t crc=0xffffffffu;
 for(unsigned n=0;n<bytes/4;++n)crc=crc_word(crc,p[n]);
 return ~crc;
}
#endif
static uint32_t ticks(void) {
 uint32_t value;
 __asm__ volatile("csrr %0,mcycle":"=r"(value));
 return value;
}
#ifdef FULL74_TARGET_OSD
static uint32_t osd_read(unsigned a){return NPU(a);}
static void osd_write(unsigned a,uint32_t v){NPU(a)=v;}
static uint32_t osd_ticks(void){return ticks();}
static void osd_fence(void){__asm__ volatile("fence iorw,iorw":::"memory");}
static void osd_record(unsigned i,const uint32_t *words) {
 text("N74_DETECTION index=");hex(i);
 for(unsigned w=0;w<6;++w){text(" word=");hex(words[w]);}
 text("\r\n");
}
static void osd_committed(uint32_t id,uint32_t generation,uint32_t count) {
 text("N74_OSD id=");hex(id);text(" generation=");hex(generation);
 text(" count=");hex(count);text(" status=");hex(NPU(0x700));text("\r\n");
}
#include "npu_target_osd.h"
#endif
static unsigned get_byte(void) {
 uint32_t begin=ticks();
 while(!(REG(0x10000004u)&2u))if(ticks()-begin>625000000u)fail(0x7401);
 return REG(0x10000008u)&255u;
}
static unsigned span_number;
static uint32_t payload_crc=0xffffffffu;
static void load_span(uint32_t offset,unsigned bytes) {
 text("N74_LOAD index=");hex(span_number);text(" offset=");hex(offset);text(" bytes=");hex(bytes);text("\r\n");
 volatile uint32_t *p=(volatile uint32_t *)(0x90000000u+offset);
 for(unsigned n=0;n<bytes/4;++n) {
  uint32_t value=0;
  for(unsigned b=0;b<4;++b)value|=get_byte()<<(b*8);
  p[n]=value;
 }
 __asm__ volatile("fence iorw,iorw":::"memory");
 uint32_t crc=0xffffffffu;
 for(unsigned n=0;n<bytes/4;++n){uint32_t v=p[n];crc=crc_word(crc,v);payload_crc=crc_word(payload_crc,v);}
 text("N74_LOADED index=");hex(span_number++);text(" crc=");hex(~crc);text("\r\n");
}
static void wait_status(uint32_t mask) {
 uint32_t begin=NPU(0x00c),status;
 do {
  status=NPU(4);
  if(status&8u)fail(0x7410|mask);
  if(NPU(0x00c)-begin>500000000u)fail(0x7420|mask);
 }while((status&mask)!=mask);
}
static unsigned irq_observations;
static void irq_ack(void) {
 if(NPU(0x044)&1u) {
  if(!(REG(0x10005000u)&2u))fail(0x7430);
  ++irq_observations;
  NPU(0x044)=1;
  for(unsigned i=0;i<32;++i)(void)NPU(0x044);
  if(NPU(0x044)&1u)fail(0x7431);
  REG(0x10005000u)=2u;REG(0x10005004u)=1u;
 }
}
#ifndef FULL74_HELPERS_ONLY
static void check_output(unsigned op,uint32_t cycles,uint32_t products) {
 if(products!=full74_ops[op].products)fail(0x7500+op);
 uint32_t crc=region_crc(full74_ops[op].dst,full74_ops[op].bytes);
 text("N74_OP op=");hex(op);text(" cycles=");hex(cycles);text(" products=");hex(products);text(" crc=");hex(crc);text("\r\n");
 if(crc!=full74_ops[op].crc)fail(0x7600+op);
}
#endif
#if defined(FULL74_INPUT_DIAGNOSTIC) || defined(FULL74_VERIFY_TILE_BYTES)
static void diagnostic_region(unsigned region,uint32_t address,unsigned bytes) {
 text("N74_DIAGNOSTIC_BEGIN region=");hex(region);text(" address=");hex(address);
 text(" bytes=");hex(bytes);text("\r\n");
 volatile const uint32_t *p=(volatile const uint32_t *)address;
 for(unsigned i=0;i<bytes/4;++i){uint32_t v=p[i];for(unsigned b=0;b<4;++b){put(v&255u);v>>=8;}}
 text("\r\nN74_DIAGNOSTIC_END\r\n");
}
#endif
#ifndef FULL74_HELPERS_ONLY
int main(void) {
 text("N74_BEGIN real_weights=1 output_preload=0 sd=0\r\n");
 if(NPU(0)!=0x50313704u||NPU(0x810)!=0x090f1a0bu||NPU(4)!=0)fail(0x7400);
 for(unsigned op=0;op<74;++op) {
  const struct full74_op *d=&full74_ops[op];
  if(d->weight)for(unsigned oc=0;oc<d->cout/16;++oc) {
   for(unsigned ic=0;ic<(d->cin+15)/16;++ic) {
    unsigned bytes=d->k*d->k*(d->cin<16?d->cin:16)*16;
    load_span(d->weight+oc*0x20000u+ic*4096u,(bytes+31u)&~31u);
   }
   load_span(d->bias+oc*64u,64u);
  }
  volatile uint32_t *tail=(volatile uint32_t *)(0x90000000u+d->dst+d->bytes);
  for(unsigned n=0;n<8;++n)tail[n]=0;
 }
 if(span_number!=FULL74_SPANS||~payload_crc!=FULL74_PAYLOAD_CRC)fail(0x7440);
 __asm__ volatile("fence iorw,iorw":::"memory");
 snapshot(0);text("N74_READY send_one_frame_then_g\r\n");
 unsigned snapshots=1;
 for(;;) {
  unsigned c=get_byte();
  if(c=='s')snapshot(snapshots++);
  else if(c=='g')break;
  else fail(0x7441);
 }
 uint32_t start=NPU(0x00c),cpu_start=ticks();
 NPU(8)=1;wait_status(2u);
 uint32_t prefix_cycles=NPU(0x00c)-start;
#ifdef FULL74_INPUT_DIAGNOSTIC
 text("N74_DIAGNOSTIC_PREFIX cycles=");hex(prefix_cycles);text(" status=");hex(NPU(4));
 text(" source_base=");hex(NPU(0x0b4));text(" source_id=");hex(NPU(0x0b8));text("\r\n");
 /* W0 is at cached CPU0x80000000, not an alias of0x90000000. After fresh
  * configuration this is its first CPU read, with input already stopped. */
 diagnostic_region(0,0x80000000u,3686400u);
 diagnostic_region(1,0x90400000u,6553600u);
 diagnostic_region(2,0x92400000u,1228800u);
 diagnostic_region(3,0x90000000u+full74_ops[0].dst,full74_ops[0].bytes);
 diagnostic_region(4,0x90000000u+full74_ops[1].dst,full74_ops[1].bytes);
 snapshot(snapshots);text("N74_DIAGNOSTIC_DONE numerical_pass_not_claimed=1\r\n");
 for(;;){}
#endif
#ifdef FULL74_VERIFY_TILE_BYTES
 uint32_t dump_npu=NPU(0x00c),dump_cpu=ticks();
 diagnostic_region(1,0x90400000u,6553600u);
 if(get_byte()!='v')fail(0x7446);
 start+=NPU(0x00c)-dump_npu;cpu_start+=ticks()-dump_cpu;
 text("N74_TIMING input_dump_excluded=1\r\n");
#endif
 if(region_crc(0x00400000u,6553600u)!=FULL74_INPUT_CRC||
    region_crc(0x02400000u,1228800u)!=FULL74_RESIZE_CRC)fail(0x7442);
 check_output(0,prefix_cycles,NPU(0x018));check_output(1,0,NPU(0x01c));
 irq_ack();NPU(8)=2;wait_status(4u);
 for(unsigned n=0;n<FULL74_POST_CONFIGS;++n)NPU(full74_post_config[n][0])=full74_post_config[n][1];
 uint32_t active_cycles=prefix_cycles;
 for(unsigned op=2;op<74;++op) {
  wait_status(0x40u);
  uint32_t begin=NPU(0x00c);
  NPU(0x02c)=op;NPU(8)=4;wait_status(0x20u);
  uint32_t elapsed=NPU(0x00c)-begin;active_cycles+=elapsed;
  if(NPU(0x030)!=op||NPU(0x038)!=0)fail(0x7700+op);
  check_output(op,elapsed,NPU(0x034));irq_ack();NPU(8)=8;
  if(op==61)NPU(0x600)=1;
 }
 uint32_t post_begin=NPU(0x00c);
 while(!(NPU(0x600)&2u))if((NPU(0x600)&4u)||NPU(0x00c)-post_begin>500000000u)fail(0x7443);
 wait_status(0x10u);
 if(NPU(0x024)!=FULL74_MACS_LO||NPU(0x028)!=FULL74_MACS_HI||
    NPU(0x020)!=256u||NPU(0x0b4)!=0||NPU(0x0b8)!=1)fail(0x7444);
 for(unsigned n=0;n<FULL74_POST_CHECKS;++n) {
  uint32_t a=full74_post_expected[n][0],v=NPU(a);
  text("N74_POST addr=");hex(a);text(" data=");hex(v);text("\r\n");
  if(v!=full74_post_expected[n][1])fail(0x7445);
 }
#ifdef FULL74_TARGET_OSD
 unsigned osd_error=target_submit_osd();
 if(osd_error)fail(0x7800u+osd_error);
#endif
 text("N74_DONE active_cycles=");hex(active_cycles);text(" elapsed_cycles=");hex(NPU(0x00c)-start);
 text(" cpu_cycles=");hex(ticks()-cpu_start);text(" irq_observations=");hex(irq_observations);
 text(" macs_lo=");hex(NPU(0x024));text(" macs_hi=");hex(NPU(0x028));text("\r\n");
 snapshot(snapshots);
 for(unsigned n=0;n<6;++n) {
  unsigned op=full74_heads[n];const struct full74_op *d=&full74_ops[op];
  volatile const uint32_t *p=(volatile const uint32_t *)(0x90000000u+d->dst);
  text("N74_BINARY_BEGIN op=");hex(op);text(" bytes=");hex(d->bytes);text("\r\n");
  for(unsigned i=0;i<d->bytes/4;++i){uint32_t v=p[i];for(unsigned b=0;b<4;++b){put(v&255u);v>>=8;}}
  text("\r\nN74_BINARY_END\r\n");
 }
 NPU(0x600)=2;irq_ack();
 text("N74_PASS ops=74 numeric_crc=74 post=1 sd=0 face=0\r\n");
 for(;;){}
}
#endif
