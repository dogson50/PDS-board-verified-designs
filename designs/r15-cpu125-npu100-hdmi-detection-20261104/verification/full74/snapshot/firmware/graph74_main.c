#include <stdint.h>
#include "graph74.h"
#include "npu_program.h"
#define MMIO ((volatile uint32_t*)0x10003000u)
static inline void wr(unsigned a,unsigned v){MMIO[a/4]=v;}
static inline unsigned rd(unsigned a){return MMIO[a/4];}
__attribute__((noreturn)) static void fail(unsigned c){wr(0xf0,0xbad00000u|c);for(;;){}}
static void wait_mask(unsigned mask){unsigned t=rd(0xc),s;do{s=rd(4);if(s&8)fail(2);if(rd(0xc)-t>50000000)fail(3);}while(!(s&mask));}
static unsigned products(unsigned i){const unsigned *d=p125_graph74[i];return d[P125_KIND]==1?d[P125_H]*d[P125_W]*d[P125_CIN]*d[P125_COUT]*d[P125_K]*d[P125_K]:0;}
int main(void){
 if(rd(0)!=0x50313701u)fail(1);
 wr(0x80,1);
 for(unsigned i=0;i<NPU_PROGRAM_WORDS;i++){
  wr(0x84,npu_program[i].opcode);wr(0x88,npu_program[i].data);
 }
 if(rd(0x90)!=NPU_PROGRAM_WORDS)fail(0x390);
 wr(0x8c,1);
 unsigned begin=rd(0xc);wr(0x80,2);
 while(rd(0x80)&1u){if((rd(0x80)&2u)||(rd(4)&8u))fail(0x380);}
 if(rd(0x94)!=1)fail(0x394);
 unsigned t=rd(0xc),ps;
 do{ps=rd(0x600);if(ps&4)fail(0x200);if(rd(0xc)-t>50000000)fail(0x201);}while(!(ps&2));
 if(rd(0x604)!=8400u)fail(0x604);
 if(rd(0x674)!=25u)fail(0x674);
 if(rd(0x678)!=25u)fail(0x678);
 if(rd(0x67c)!=1044968u)fail(0x67c);
 if(rd(0x680)!=4u)fail(0x680);
 if(rd(0x69c)!=35u)fail(0x69c);
 if(rd(0x6a0)!=56397930u)fail(0x6a0);
 wr(0x650,0);
 if(rd(0x684)!=199u)fail(0x800);
 if(rd(0x688)!=275u)fail(0x804);
 if(rd(0x68c)!=266u)fail(0x808);
 if(rd(0x690)!=443u)fail(0x80c);
 if(rd(0x694)!=57723u)fail(0x810);
 if(rd(0x698)!=7334u)fail(0x814);
 wr(0x650,1);
 if(rd(0x684)!=260u)fail(0x820);
 if(rd(0x688)!=273u)fail(0x824);
 if(rd(0x68c)!=301u)fail(0x828);
 if(rd(0x690)!=422u)fail(0x82c);
 if(rd(0x694)!=42687u)fail(0x830);
 if(rd(0x698)!=7217u)fail(0x834);
 wr(0x650,2);
 if(rd(0x684)!=417u)fail(0x840);
 if(rd(0x688)!=283u)fail(0x844);
 if(rd(0x68c)!=455u)fail(0x848);
 if(rd(0x690)!=428u)fail(0x84c);
 if(rd(0x694)!=32768u)fail(0x850);
 if(rd(0x698)!=7347u)fail(0x854);
 wr(0x650,3);
 if(rd(0x684)!=195u)fail(0x860);
 if(rd(0x688)!=218u)fail(0x864);
 if(rd(0x68c)!=452u)fail(0x868);
 if(rd(0x690)!=389u)fail(0x86c);
 if(rd(0x694)!=360448u)fail(0x870);
 if(rd(0x698)!=8191u)fail(0x874);
 unsigned elapsed=rd(0xc)-begin;
 wr(0xe0,elapsed);wr(0xe4,74);wr(0xe8,rd(0x24));wr(0xf4,rd(0x28));wr(0xec,rd(0x14)-rd(0x10));
 if(rd(0x24)!=76488704u||rd(0x28)!=1u)fail(5);
 wr(0xf0,0x600dcafeu);for(;;){}
}
