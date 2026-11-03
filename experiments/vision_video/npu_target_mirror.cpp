#include "Vtb_npu_target_mirror.h"
#include "verilated.h"
#include <cstdint>
#include <cstring>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <vector>
static void check(bool ok,const char *message){if(!ok)throw std::runtime_error(message);}
static unsigned tile(unsigned y,unsigned x){return (((y/4)*160+x/4)*16+(y%4)*4+x%4)*16;}
int main(int argc,char **argv){try{
 check(argc==2,"TILE4 reference path required");
 std::vector<uint8_t> golden(6553600);std::ifstream f(argv[1],std::ios::binary);
 f.read(reinterpret_cast<char*>(golden.data()),golden.size());check(bool(f),"reference incomplete");
 for(unsigned mode=0;mode<3;++mode){
  Vtb_npu_target_mirror d;unsigned sent=0,bytes=0;
  for(unsigned cycle=0;cycle<4000000;++cycle){
   d.clk=0;d.rst_n=cycle>=8;
   d.s_valid=d.rst_n&&sent<409600&&(mode!=1||cycle%7!=0);
   d.m_ready=mode==0||cycle%13<3;
   unsigned off=sent<409600?tile(sent/640,sent%640):0;
   d.s_rgb=mode==2?((sent*0x17395bu) & 0x7f7f7fu):golden[off]|(golden[off+1]<<8)|(golden[off+2]<<16);
   d.s_tag=(uint64_t(19)<<56)|(uint64_t(sent)<<24);d.s_last=sent==409599;
   d.eval();bool put=d.s_valid&&d.s_ready,take=d.m_valid&&d.m_ready,last=d.m_last;
   if(take){unsigned address=d.m_addr-0x10400000;
    check(address==bytes,"mirror address sequence");
    for(unsigned i=0;i<32;++i){unsigned expected=golden[address+i];
     if(mode==2){unsigned p=(address+i)/16,b=p/16,within=p%16;
      unsigned y=b/160*4+within/4,x=b%160*4+within%4,c=(address+i)%16;
      expected=c<3?(((y*640+x)*0x17395bu & 0x7f7f7fu)>>(c*8))&255:0;}
     if(((d.m_data[i/4]>>(8*(i%4)))&255)!=expected){
      std::cerr<<"FIRST_BAD offset="<<address+i<<std::endl;throw std::runtime_error("mirror byte mismatch");}}
    bytes+=32;
   }
   d.clk=1;d.eval();check(!d.error,"mirror protocol error");if(put)++sent;
   if(take&&last){check(sent==409600&&bytes==6553600,"mirror coverage");
    std::cout<<"PASS_MIRROR mode="<<mode<<" bytes="<<bytes<<" cycles="<<cycle<<std::endl;break;}
   check(cycle!=3999999,"mirror watchdog");
  }
 }
 return 0;
}catch(const std::exception &e){std::cerr<<e.what()<<std::endl;return 1;}}
