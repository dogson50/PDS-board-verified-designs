#include <stdint.h>
#include "graph74.h"
#define MMIO ((volatile uint32_t*)0x10003000u)
static inline void wr(unsigned a,unsigned v){MMIO[a/4]=v;}
static inline unsigned rd(unsigned a){return MMIO[a/4];}
__attribute__((noreturn)) static void fail(unsigned c){wr(0xf0,0xbad00000u|c);for(;;){}}
static void wait_mask(unsigned mask){unsigned t=rd(0xc),s;do{s=rd(4);if(s&8)fail(2);if(rd(0xc)-t>50000000)fail(3);}while(!(s&mask));}
static unsigned products(unsigned i){const unsigned *d=p125_graph74[i];return d[P125_KIND]==1?d[P125_H]*d[P125_W]*d[P125_CIN]*d[P125_COUT]*d[P125_K]*d[P125_K]:0;}
int main(void){
 if(rd(0)!=0x50313700u)fail(1);
 unsigned begin=rd(0xc);wr(8,1);wait_mask(2);
 if(rd(0x18)!=products(0)||rd(0x1c)!=products(1)||rd(0x20)!=1024)fail(4);
 wr(0xf0,0x91000000u);wr(8,2);wait_mask(4);wr(0xf0,0x91000001u);
 // Configure after run_n exists; each head still waits for both real producer fences.
 wr(0x610,0x01f53b00u);
 wr(0x614,0x020b1e00u);
 wr(0x618,0x00500050u);
 wr(0x61c,0x00000008u);
 wr(0x620,0x02161100u);
 wr(0x624,0x021b8c00u);
 wr(0x628,0x00280028u);
 wr(0x62c,0x00000010u);
 wr(0x630,0x021e4b00u);
 wr(0x634,0x021fac00u);
 wr(0x638,0x00140014u);
 wr(0x63c,0x00000020u);
 wr(0x640,26214);
 for(unsigned i=2;i<74;i++){
  wait_mask(64);wr(0x2c,i);wr(8,4);wait_mask(32);
  if(rd(0x30)!=i||rd(0x34)!=products(i)||rd(0x38)!=0)fail(0x100u+i);
  wr(0xf0,0x91000000u|i);wr(8,8);
  if(i==61)wr(0x600,1);
 }
 unsigned t=rd(0xc),ps;
 do{ps=rd(0x600);if(ps&4)fail(0x200);if(rd(0xc)-t>50000000)fail(0x201);}while(!(ps&2));
 if(rd(0x604)!=8400u)fail(0x604);
 if(rd(0x674)!=28u)fail(0x674);
 if(rd(0x678)!=28u)fail(0x678);
 if(rd(0x67c)!=579111u)fail(0x67c);
 if(rd(0x680)!=4u)fail(0x680);
 if(rd(0x69c)!=41u)fail(0x69c);
 if(rd(0x6a0)!=1797171503u)fail(0x6a0);
 wr(0x650,0);
 if(rd(0x684)!=200u)fail(0x800);
 if(rd(0x688)!=271u)fail(0x804);
 if(rd(0x68c)!=267u)fail(0x808);
 if(rd(0x690)!=444u)fail(0x80c);
 if(rd(0x694)!=57723u)fail(0x810);
 if(rd(0x698)!=7294u)fail(0x814);
 wr(0x650,1);
 if(rd(0x684)!=260u)fail(0x820);
 if(rd(0x688)!=273u)fail(0x824);
 if(rd(0x68c)!=300u)fail(0x828);
 if(rd(0x690)!=424u)fail(0x82c);
 if(rd(0x694)!=42687u)fail(0x830);
 if(rd(0x698)!=7217u)fail(0x834);
 wr(0x650,2);
 if(rd(0x684)!=194u)fail(0x840);
 if(rd(0x688)!=216u)fail(0x844);
 if(rd(0x68c)!=455u)fail(0x848);
 if(rd(0x690)!=384u)fail(0x84c);
 if(rd(0x694)!=366520u)fail(0x850);
 if(rd(0x698)!=8210u)fail(0x854);
 wr(0x650,3);
 if(rd(0x684)!=410u)fail(0x860);
 if(rd(0x688)!=281u)fail(0x864);
 if(rd(0x68c)!=455u)fail(0x868);
 if(rd(0x690)!=429u)fail(0x86c);
 if(rd(0x694)!=34813u)fail(0x870);
 if(rd(0x698)!=7347u)fail(0x874);
 unsigned elapsed=rd(0xc)-begin;
 wr(0xe0,elapsed);wr(0xe4,74);wr(0xe8,rd(0x24));wr(0xf4,rd(0x28));wr(0xec,rd(0x14)-rd(0x10));
 if(rd(0x24)!=76488704u||rd(0x28)!=1u)fail(5);
 wr(0xf0,0x600dcafeu);for(;;){}
}
