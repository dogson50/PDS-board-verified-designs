/* Reuse the validated low-level loader/MMIO/CRC/OSD helpers. */
#define FULL74_HELPERS_ONLY
#ifdef FULL74_CAMERA
#define FULL74_ALLOW_EMPTY_OSD
#endif
#include "npu_full74.c"
#ifndef FULL74_CAMERA
#include "stream_config.h"
#endif
#ifndef FULL74_FRAME_COUNT
#define FULL74_FRAME_COUNT 2
#endif
#if defined(FULL74_LIVE) && !defined(FULL74_CAMERA)
#error FULL74_LIVE requires a previously qualified camera configuration
#endif

static unsigned checked_ops;
static void stream_check(unsigned frame,unsigned op,uint32_t cycles,uint32_t products) {
 if(products!=full74_ops[op].products)fail(0x7500+op);
 if(op!=checked_ops++)fail(0x7950);
#ifdef FULL74_LIVE
 (void)frame;(void)cycles;
#else
 text("N74_OP op=");hex(op);text(" cycles=");hex(cycles);
 text(" products=");hex(products);text(" crc=");
 uint32_t crc=region_crc(full74_ops[op].dst,full74_ops[op].bytes);
 hex(crc);
 text("\r\n");
#ifndef FULL74_CAMERA
 if(crc!=stream_crc[frame][op])fail(0x7600+op);
#else
 (void)frame;
#endif
#endif
}

static void stream_rearm(unsigned expected) {
 NPU(0x600)=2;irq_ack();
 if(NPU(0x044)&1u)fail(0x7901);
 NPU(0x048)=1;
 uint32_t begin=ticks();
 for(;;) {
  if(NPU(0x048)&12u)fail(0x7902);
  if(!(NPU(0x048)&1u)&&NPU(0x04c)==expected)break;
  if(ticks()-begin>12500000u)fail(0x7903);
 }
 if(NPU(4)||NPU(0x044))fail(0x7904);
 text("N74_REARM generation=");hex(expected);text(" status=");hex(NPU(0x048));text("\r\n");
}

#ifdef FULL74_RX_CAPTURE
static void receive_capture(void) {
 if(NPU(0x820)!=0x52435031u)fail(0x7940);
 uint32_t flags=NPU(0x824),bytes=NPU(0x828),packet=NPU(0x82c);
 if(flags!=1||!bytes||bytes>2048u)fail(0x7941);
 text("N74_RX_CAPTURE_BEGIN bytes=");hex(bytes);text(" packet=");hex(packet);text(" flags=");hex(flags);text("\r\n");
 (void)NPU(0x830);(void)NPU(0x824);(void)NPU(0x824);
 for(unsigned n=0;n<bytes;++n)put(NPU(0x834)&255u);
 text("\r\nN74_RX_CAPTURE_END STOP_NO_RETRY\r\n");
 for(;;){}
}
#endif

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
 unsigned snapshots=0,last_input_sequence=0;
#if FULL74_FRAME_COUNT
 for(unsigned frame=0;frame<FULL74_FRAME_COUNT;++frame) {
#else
 for(unsigned frame=0;;++frame) {
#endif
  snapshot(snapshots++);
  text("N74_FRAME_BEGIN index=");hex(frame);text("\r\n");
  text("N74_READY send_one_frame_then_g\r\n");
  for(;;) {
   unsigned c=get_byte();
   if(c=='s')snapshot(snapshots++);
#ifdef FULL74_RX_CAPTURE
   else if(c=='d')receive_capture();
#endif
   else if(c=='g')break;
   else fail(0x7441);
  }
  uint32_t input_sequence=frame+1u;
#ifdef FULL74_LIVE
  input_sequence=0;
  for(unsigned b=0;b<4;++b)input_sequence|=(uint32_t)get_byte()<<(8*b);
#endif
  if(!input_sequence||input_sequence<=last_input_sequence)fail(0x7951);
  uint32_t start=NPU(0x00c),cpu_start=ticks();
  checked_ops=0;
  irq_observations=0;
  NPU(8)=1;wait_status(2u);
  uint32_t prefix_cycles=NPU(0x00c)-start;
#ifdef FULL74_LIVE
  text("N74_INPUT tile_crc=unchecked resize_crc=unchecked\r\n");
#else
  uint32_t input_crc=region_crc(0x00400000u,6553600u);
  uint32_t resize_crc=region_crc(0x02400000u,1228800u);
  text("N74_INPUT tile_crc=");hex(input_crc);text(" resize_crc=");hex(resize_crc);text("\r\n");
#ifndef FULL74_CAMERA
  if(input_crc!=stream_input_crc[frame]||resize_crc!=stream_resize_crc[frame])fail(0x7442);
#endif
#endif
  stream_check(frame,0,prefix_cycles,NPU(0x018));stream_check(frame,1,0,NPU(0x01c));
  uint32_t prefix_end=ticks();
  irq_ack();NPU(8)=2;wait_status(4u);
  for(unsigned n=0;n<FULL74_POST_CONFIGS;++n)NPU(full74_post_config[n][0])=full74_post_config[n][1];
  uint32_t active=prefix_cycles;
  for(unsigned op=2;op<74;++op) {
   wait_status(0x40u);uint32_t begin=NPU(0x00c);
   NPU(0x02c)=op;NPU(8)=4;wait_status(0x20u);
   uint32_t elapsed=NPU(0x00c)-begin;active+=elapsed;
   if(NPU(0x030)!=op||NPU(0x038))fail(0x7700+op);
   stream_check(frame,op,elapsed,NPU(0x034));irq_ack();NPU(8)=8;
   if(op==61)NPU(0x600)=1;
  }
  uint32_t graph_end=ticks(),begin=NPU(0x00c);
  while(!(NPU(0x600)&2u))if((NPU(0x600)&4u)||NPU(0x00c)-begin>500000000u)fail(0x7443);
  wait_status(0x10u);
  uint32_t post_end=ticks();
  if(NPU(0x024)!=FULL74_MACS_LO||NPU(0x028)!=FULL74_MACS_HI||NPU(0x020)!=256u||
     NPU(0x0b4)!=(((input_sequence-1u)%3u)<<24)||NPU(0x0b8)!=input_sequence)fail(0x7444);
  last_input_sequence=input_sequence;
  for(unsigned n=0;n<FULL74_POST_CHECKS;++n) {
   uint32_t a=full74_post_expected[n][0],v=NPU(a);
   text("N74_POST addr=");hex(a);text(" data=");hex(v);text("\r\n");
#ifndef FULL74_CAMERA
   if(v!=stream_post[frame][n])fail(0x7445);
#endif
  }
  unsigned error=target_submit_osd();
  if(error)fail(0x7800+error);
#ifdef FULL74_LIVE
  uint32_t osd_end=ticks();
  text("N74_GRAPH ops=");hex(checked_ops);text(" crc=unchecked\r\n");
  text("N74_STAGE prefix_cpu_cycles=");hex(prefix_end-cpu_start);
  text(" graph_cpu_cycles=");hex(graph_end-prefix_end);
  text(" post_cpu_cycles=");hex(post_end-graph_end);
  text(" osd_cpu_cycles=");hex(osd_end-post_end);text("\r\n");
#else
  (void)prefix_end;(void)graph_end;(void)post_end;
#endif
  text("N74_DONE active_cycles=");hex(active);text(" elapsed_cycles=");hex(NPU(0x00c)-start);
  text(" cpu_cycles=");hex(ticks()-cpu_start);text(" irq_observations=");hex(irq_observations);
  text(" macs_lo=");hex(NPU(0x024));text(" macs_hi=");hex(NPU(0x028));text("\r\n");
  snapshot(snapshots++);
#ifndef FULL74_LIVE
  for(unsigned n=0;n<6;++n) {
   unsigned op=full74_heads[n];const struct full74_op *d=&full74_ops[op];
   volatile const uint32_t *p=(volatile const uint32_t *)(0x90000000u+d->dst);
   text("N74_BINARY_BEGIN op=");hex(op);text(" bytes=");hex(d->bytes);text("\r\n");
   for(unsigned i=0;i<d->bytes/4;++i){uint32_t v=p[i];for(unsigned b=0;b<4;++b){put(v&255u);v>>=8;}}
   text("\r\nN74_BINARY_END\r\n");
  }
#endif
  NPU(0x600)=2;irq_ack();
#ifdef FULL74_LIVE
  text("N74_CAMERA_LIVE_DONE ops=74 numeric_crc_checked=0 head_dump=0 post=1 sd=0 face=0\r\n");
#elif defined(FULL74_CAMERA)
  text("N74_CAMERA_DONE ops=74 numeric_crc_checked=0 post=1 sd=0 face=0\r\n");
#else
  text("N74_PASS ops=74 numeric_crc=74 post=1 sd=0 face=0\r\n");
#endif
  stream_rearm(frame+1u);
 }
#ifdef FULL74_CAMERA
 text("N74_STREAM_COMPLETE frames=");hex(FULL74_FRAME_COUNT);
 text(" weights_loaded_once=1 camera=1 face=0\r\n");
#else
 text("N74_STREAM_PASS frames=2 weights_loaded_once=1 camera=0 face=0\r\n");
#endif
 for(;;){}
}
