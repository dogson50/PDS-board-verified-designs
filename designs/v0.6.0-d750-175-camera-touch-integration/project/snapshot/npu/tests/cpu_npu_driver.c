// Freestanding S30 smoke/regression driver. Shared pointers bypass L1/L2.
#include <stdint.h>
#define NPU ((volatile uint32_t *)0x10003000u)
#define SRC ((volatile uint8_t *)0x90000108u)
#define DST ((volatile uint8_t *)0x90002008u)
// Result mailbox lives in the uncached shared DDR window.  Keeping the
// signature out of boot SRAM avoids a false negative from a dirty L1 line:
// the CPU can reach the terminal loop before a cached boot-SRAM store is
// written back, while the integration testbench must observe the result.
#define RESULT (*(volatile uint32_t *)0x9000f000u)
#define DETAIL (*(volatile uint32_t *)0x9000f004u)
static void fail(uint32_t code) { DETAIL=code; RESULT=0xbad00001u; for(;;){} }
static void wr(uint32_t off,uint32_t value) { NPU[off/4]=value; }
static uint32_t rd(uint32_t off) { return NPU[off/4]; }
static void launch(unsigned channels) {
 wr(0x204,0x108);wr(0x208,0x2008);wr(0x20c,16);
 wr(0x214,channels);wr(0x218,3);wr(0x200,1);
}
static void finish(void) {
 unsigned limit=100000;
 uint32_t s;
 do {s=rd(0x200);if(s&16)fail(0x700|s);if(--limit==0)fail(0x100);}while(!(s&2));
 if((s&12)!=0)fail(0x200|s);
 wr(0x200,2);
}
int main(void) {
 RESULT=0;DETAIL=0;
 if(rd(0)!=0x4e505532u)fail(1);
 // R17's uncached CPU DDR writer accepts full 32-bit strobes. Pack bytes
 // explicitly; CPU SB/SH to shared DDR is an existing unsupported operation.
 volatile uint32_t *src_words=(volatile uint32_t *)SRC;
 for(unsigned i=0;i<4;i++) {
  uint32_t packed=0;
  for(unsigned b=0;b<4;b++)packed|=(uint32_t)(uint8_t)(0x81+(i*4+b)*7)<<(b*8);
  src_words[i]=packed;
 }
 for(unsigned shape=0;shape<3;shape++) {
  unsigned c=(shape==0)?1:(shape==1)?8:16;
  volatile uint32_t *fill=(volatile uint32_t *)(DST-32);
  for(unsigned i=0;i<144;i++)fill[i]=0x5a5a5a5au;
  launch(c);finish();
  // The current CPU DDR fabric accepts aligned 32-bit AXI word transfers.
  // Check every output byte through word reads so this test does not rely on
  // unsupported byte-sized AXI requests while still validating the complete
  // 16-byte result records.
  volatile uint32_t *dst_words=(volatile uint32_t *)DST;
  for(unsigned w=0;w<c*4;w++) {
   uint32_t expected=(w%4==0)?(uint32_t)(uint8_t)(0x81+(w/4)*7):0;
   if(dst_words[w]!=expected)fail(0x10000u|c*512+w);
  }
  if(dst_words[-1]!=0x5a5a5a5au || dst_words[c*4]!=0x5a5a5a5au)fail(0x30000u|c);
 }
 // Background owner and foreground tensor overlap CPU's shared DDR writes.
 wr(0x084,0x16008);wr(0x088,131);
 // PF26 requires a fenced configuration/acceptance edge. Submit the tensor
 // before starting the concurrent writer, matching the public owner contract.
 launch(8);wr(0x080,1);
 volatile uint32_t *scratch=(volatile uint32_t *)0x90020000u;
 for(unsigned i=0;i<128;i++)scratch[i]=0xabc00000u+i;
 finish();
 for(unsigned i=0;i<128;i++)if(scratch[i]!=0xabc00000u+i)fail(0x40000u|i);
 volatile uint32_t *bg=(volatile uint32_t *)0x90016008u;
 for(unsigned i=0;i<131;i++) {
  if(bg[i*2]!=i || bg[i*2+1]!=0x51a70000u)fail(0x50000u|i);
 }
 // Exercise the retained CPU private cached window alongside NPU buffers.
 volatile uint32_t *private=(volatile uint32_t *)0x84060000u;
 for(unsigned i=0;i<2048;i++)private[i]=0x12340000u+i;
 for(unsigned i=0;i<2048;i++)if(private[i]!=0x12340000u+i)fail(0x60000u|i);
 DETAIL=0x00040003u;RESULT=0x600d600du;
 for(;;){}
}
