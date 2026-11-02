/* Real prefix arithmetic smoke, not the SD loader or full Graph74 app. */
#define main unused_video_snapshot_main
#include "video_diag_snapshot.c"
#undef main
#include "prefix_config.h"

static uint32_t crc_add(uint32_t crc, uint32_t word) {
 for (unsigned b=0;b<4;++b) {
  crc ^= word & 255u; word >>= 8;
  for (unsigned i=0;i<8;++i) crc=(crc>>1)^((0u-(crc&1u))&0xedb88320u);
 }
 return crc;
}
static uint32_t region_crc(uint32_t offset, unsigned bytes) {
 volatile const uint32_t *p=(volatile const uint32_t *)(0x90000000u+offset);
 uint32_t crc=0xffffffffu;
 for(unsigned i=0;i<bytes/4;++i) crc=crc_add(crc,p[i]);
 return ~crc;
}
static void check_region(unsigned label,uint32_t offset,unsigned bytes,uint32_t expected) {
 uint32_t actual=region_crc(offset,bytes);
 text("NP0_CRC region=");hex(label);text(" bytes=");hex(bytes);
 text(" actual=");hex(actual);text(" expected=");hex(expected);text("\r\n");
 if(actual!=expected)fail(0x100u+label);
}
int main(void) {
 text("NP0_BEGIN real_weights=1 golden_preload=0 sd_claim=0\r\n");
 if(NPU(0)!=0x50313704u||NPU(0x810)!=0x090f1a0bu||NPU(4)!=0u)fail(0x80);
 uint32_t crc=0xffffffffu;
 for(unsigned seg=0;seg<PREFIX_SEGMENTS;++seg) {
  const struct prefix_segment *s=&prefix_segments[seg];
  volatile uint32_t *p=(volatile uint32_t *)(0x90000000u+s->offset);
  for(unsigned i=0;i<s->words;++i)p[i]=prefix_weights[s->index+i];
 }
 __asm__ volatile("fence iorw,iorw":::"memory");
 for(unsigned seg=0;seg<PREFIX_SEGMENTS;++seg) {
  const struct prefix_segment *s=&prefix_segments[seg];
  volatile const uint32_t *p=(volatile const uint32_t *)(0x90000000u+s->offset);
  for(unsigned i=0;i<s->words;++i)crc=crc_add(crc,p[i]);
 }
 text("NP0_WEIGHTS crc=");hex(~crc);text("\r\n");
 if(~crc!=PREFIX_WEIGHTS_CRC)fail(0x81);
 snapshot(0);
 text("NP0_READY send_one_frame_then_g\r\n");
 unsigned snapshots=1;
 for(;;)if(REG(0x10000004u)&2u) {
  unsigned c=REG(0x10000008u);
  if(c=='s')snapshot(snapshots++);
  else if(c=='g')break;
  else fail(0x82);
 }
 uint32_t cpu_begin,cpu_end,begin=NPU(0x00c);
 __asm__ volatile("csrr %0,mcycle":"=r"(cpu_begin));
 NPU(8)=1;
 uint32_t status;
 do {
  status=NPU(4);
  if(status&8u)fail(0x83);
  if(NPU(0x00c)-begin>500000000u)fail(0x84);
 } while(!(status&2u));
 __asm__ volatile("csrr %0,mcycle":"=r"(cpu_end));
 text("NP0_DONE cycles=");hex(NPU(0x00c)-begin);text(" cpu_cycles=");hex(cpu_end-cpu_begin);text(" p0=");hex(NPU(0x018));
 text(" p1=");hex(NPU(0x01c));text(" peak=");hex(NPU(0x020));
 text(" source_base=");hex(NPU(0x0b4));text(" source_id=");hex(NPU(0x0b8));text("\r\n");
 if(NPU(0x018)!=44236800u||NPU(0x01c)!=117964800u||NPU(0x020)!=256u||
    NPU(0x024)!=162201600u||NPU(0x028)!=0||NPU(0x0b4)!=0||NPU(0x0b8)!=1)fail(0x85);
 // 0x9... is a distinct uncached shared region; no 0x8... alias or
 // fence-as-invalidation assumption. Read only after the native write fence.
 __asm__ volatile("fence iorw,iorw":::"memory");
 check_region(0,0x00400000u,6553600u,PREFIX_INPUT_CRC);
 check_region(1,0x02400000u,1228800u,PREFIX_RESIZE_CRC);
 check_region(2,PREFIX_OP0_OFFSET,1638400u,PREFIX_OP0_CRC);
 check_region(3,PREFIX_OP1_OFFSET,819200u,PREFIX_OP1_CRC);
 if(!(NPU(0x044)&1u))fail(0x86);
 if(!(REG(0x10005000u)&2u))fail(0x89);
 text("NP0_IRQ pending=");hex(REG(0x10005000u));text(" mode=poll_claim_no_mie\r\n");
 NPU(0x044)=1;
 if(NPU(0x044)&1u)fail(0x87);
 for(unsigned i=0;i<32;++i)(void)NPU(0x044);
 REG(0x10005000u)=2u;
 if(REG(0x10005000u)&2u)fail(0x8a);
 REG(0x10005004u)=1u;
 NPU(8)=2;
 if((NPU(4)&0x4fu)!=0x45u)fail(0x88);
 snapshot(snapshots);
 for(unsigned op=0;op<2;++op) {
  unsigned bytes=op?819200u:1638400u;
  volatile const uint32_t *p=(volatile const uint32_t *)(0x90000000u+
                                   (op?PREFIX_OP1_OFFSET:PREFIX_OP0_OFFSET));
  text("NP0_BINARY_BEGIN op=");hex(op);text(" bytes=");hex(bytes);text("\r\n");
  for(unsigned i=0;i<bytes/4;++i) {
   uint32_t word=p[i];
   for(unsigned b=0;b<4;++b){put(word&255u);word>>=8;}
  }
  text("\r\nNP0_BINARY_END\r\n");
 }
 text("NP0_PASS ops=2 full74=0 sd=0 face=0\r\n");
 for(;;){}
}
