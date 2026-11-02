/* For the isolated diagnostic bitstream only. No DDR writes or NPU start. */
#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(a))
#define NPU(a) REG(0x10003000u+(a))
static void put(unsigned c) {while(!(REG(0x10000004u)&1u)){} REG(0x10000000u)=c;}
static void text(const char *s) {while(*s)put((unsigned char)*s++);}
static void hex(uint32_t n) {for(int s=28;s>=0;s-=4)put("0123456789abcdef"[(n>>s)&15]);}
static void fail(uint32_t c) {text("RC2_VIDEO_DIAG_FAIL code=");hex(c);text("\r\n");for(;;){}}
void board_trap(void) {
 uint32_t c,p;__asm__ volatile("csrr %0,mcause":"=r"(c));__asm__ volatile("csrr %0,mepc":"=r"(p));
 text("RC2_VIDEO_DIAG_TRAP cause=");hex(c);text(" pc=");hex(p);text("\r\n");for(;;){}
}
static void snapshot(unsigned index) {
 uint32_t ignored=NPU(0x800),status=0;
 (void)ignored;
 for(unsigned wait=0;wait<200000;wait++) {
  status=NPU(0x804);
  if(!(status&1u))break;
 }
 text("VDG SNAP=");hex(index);text(" STATUS=");hex(status);
 text(" GEN=");hex(NPU(0x808));text(" ACK=");hex(NPU(0x80c));
 text(" TIMEOUT=");hex(NPU(0x814));text("\r\n");
 if(status!=2u)fail(8);
 static const unsigned sizes[4]={11,26,15,9};
 for(unsigned bank=0;bank<4;bank++)for(unsigned word=0;word<sizes[bank];word++) {
  unsigned offset=0x900u+bank*256u+word*4u;
  text("VDG ADDR=");hex(offset);text(" DATA=");hex(NPU(offset));text("\r\n");
 }
 text("VDG_END\r\n");
}
int main(void) {
 text("RC2_VIDEO_DIAG_BEGIN\r\n");
 /* 0x810 is side-effect-free, unlike the snapshot trigger at 0x800. */
 if(NPU(0)!=0x50313704u || NPU(0x810)!=0x090f1a0bu)fail(7);
 snapshot(0);
 text("VDG_READY send_s_for_snapshot\r\n");
 unsigned index=1;
 for(;;)if(REG(0x10000004u)&2u) {
  unsigned c=REG(0x10000008u);
  if(c=='s')snapshot(index++);
 }
}
