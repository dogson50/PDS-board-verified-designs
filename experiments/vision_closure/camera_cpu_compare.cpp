#include "Vvision_native_sim.h"
#include "verilated.h"
#include <array>
#include <cstring>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <vector>
static void check(bool value,const char *why){if(!value)throw std::runtime_error(why);}
struct Bench {
 Vvision_native_sim d;
 std::vector<uint8_t> priv=std::vector<uint8_t>(0x800000),video=std::vector<uint8_t>(512,0xa5),
   input=std::vector<uint8_t>(512,0xa5);
 std::array<uint8_t,32> rdata{},wheld{};
 std::array<uint8_t,256> old_video{};
 uint64_t time=0,ui=0,ar=0,aw=0,bcount=0,video_reads=0,input_reads=0,writes=0;
 uint32_t ra=0,wa=0,rl=0,wl=0,heldstrb=0;
 bool ractive=false,rv=false,last=false,wactive=false,bpending=false,bv=false,done=false,wstall=false;
 bool cache_probe=false,updated=false;
 bool evict_probe=false;
 bool irq_probe=false,masked_pending=false;
 bool rtos_probe=false,rtos_started=false;
 unsigned rtos_ticks=0;
 unsigned rtos_ecalls=0;
 bool last_exception=false;
 unsigned timer_handlers=0;
 uint64_t irq_high_cycles=0;
 unsigned fresh_frames=0;
 uint64_t warm_video_reads=0;
 uint8_t *address(uint32_t a) {
  if(a>=0x04000000&&a<0x04800000)return priv.data()+a-0x04000000;
  if(a<video.size())return video.data()+a;
  if(a>=0x12800000&&a<0x12800000+input.size())return input.data()+a-0x12800000;
  throw std::runtime_error("unmapped physical address");
 }
 void step() {
  const bool up=time%8==0,np=time%20==0;
  if(time%8==4)d.clk=0;if(time%20==10)d.npu_clk=0;
  d.rst_n=time>=160;d.npu_rst_n=time>=240;d.eval();
  if(up){
  d.clk=0;
  d.arready=!ractive&&!rv&&ui%7!=0;d.awready=!wactive&&!bpending&&!bv&&ui%5!=0;
  if(ractive&&!rv&&ui%3!=1){std::memcpy(rdata.data(),address(ra),32);last=rl==1;rv=true;}
  if(bpending&&!bv&&!wactive&&ui%5==0)bv=true;
  d.wready=wactive&&ui%4!=1;d.bvalid=bv;d.bresp=0;d.rresp=0;
  d.rvalid=rv;d.rlast=last;std::memcpy(d.rdata.data(),rdata.data(),32);
  d.eval();
  if(d.rst_n){
   bool exception=d.cpu_trap&&d.cpu_trap_exception;
   if(exception&&!last_exception){
    uint32_t instruction=0,pc=d.cpu_trap_pc;
    if(pc>=0x84000000&&pc<0x84800000-4)std::memcpy(&instruction,priv.data()+pc-0x84000000,4);
    if(rtos_probe&&d.cpu_trap_code==11&&instruction==0x00000073){
     ++rtos_ecalls;
     std::cout<<"CAMERA_RTOS_SCHEDULER_ECALL PC="<<std::hex<<pc<<std::dec<<std::endl;
    }else{
     std::cerr<<"CAMERA_FIRST_EXCEPTION PC="<<std::hex<<pc<<" cause="<<d.cpu_trap_code
      <<" tval="<<d.cpu_trap_value<<" instruction="<<instruction<<std::dec<<std::endl;
     throw std::runtime_error("real CPU access/illegal-instruction trap");
    }
   }
   last_exception=exception;
   if((irq_probe||rtos_probe)&&d.timer_irq)++irq_high_cycles;
   check(!wstall||(d.wvalid&&d.wstrb==heldstrb&&!std::memcmp(d.wdata.data(),wheld.data(),32)),"W unstable under backpressure");
   wstall=d.wvalid&&!d.wready;heldstrb=d.wstrb;std::memcpy(wheld.data(),d.wdata.data(),32);
   if(d.bvalid&&d.bready){bv=false;bpending=false;++bcount;}
   if(d.awvalid&&d.awready){check(!wactive&&!bpending&&d.awsize==5&&d.awburst==1&&!(d.awaddr&31),"AW protocol");wa=d.awaddr;wl=d.awlen+1;wactive=true;++aw;}
   if(d.wvalid&&d.wready){check(wactive&&d.wlast==(wl==1),"WLAST protocol");
    auto *p=address(wa);const auto *bytes=reinterpret_cast<const uint8_t *>(d.wdata.data());
    for(unsigned n=0;n<32;++n)if((d.wstrb>>n)&1u){
     if(wa>=0x12800000){check(wa+n<0x12800000+192,"destination write out of range");++writes;}
     else check(wa>=0x04000000&&wa<0x04800000,"unexpected write to immutable video");
     p[n]=bytes[n];
    }
    wa+=32;if(--wl==0){wactive=false;bpending=true;}
   }
   if(d.arvalid&&d.arready){check(!ractive&&!rv&&d.arsize==5&&d.arburst==1&&!(d.araddr&31),"AR protocol");
    ra=d.araddr;rl=d.arlen+1;ractive=true;++ar;
   }
   if(d.rvalid&&d.rready){
    if(ra<video.size())++video_reads;
    if(ra>=0x12800000&&ra<0x12800000+192)++input_reads;
    rv=false;ra+=32;if(--rl==0)ractive=false;
   }
   if(d.wr_valid_i&&d.wr_ready_o&&d.wr_addr_i==0xf0){
    if(rtos_probe&&d.wr_data_i==0xca200001){
     check(!rtos_started,"duplicate RTOS camera start");rtos_started=true;
    }else if(rtos_probe&&(d.wr_data_i&0xffff0000u)==0xca300000u){
     check(d.wr_data_i==0xca300001u+rtos_ticks,"RTOS timer reload order");++rtos_ticks;
    }else if(rtos_probe&&d.wr_data_i==0xca200002){
     check(rtos_started&&fresh_frames==2&&rtos_ticks>=4&&rtos_ecalls>=2&&irq_high_cycles&&
       !ractive&&!rv&&aw==bcount&&!wactive&&!bpending&&!bv,"RTOS scheduler/copy/drain coverage");
     std::cout<<"CAMERA_REAL_FREERTOS_EVICTION_PASS ticks="<<rtos_ticks<<" ecalls="<<rtos_ecalls
      <<" fresh_frames=2 stale_negative=1 bytes=384 cycles="<<ui<<std::endl;done=true;
    }else if(irq_probe&&d.wr_data_i==0xca110001){
     check(!masked_pending&&timer_handlers==0&&d.timer_irq,"pending timer must remain masked across eviction");
     masked_pending=true;
     std::cout<<"CAMERA_EVICT_MASKED_TIMER_PENDING cycles="<<ui<<std::endl;
    }else if(irq_probe&&(d.wr_data_i==0xca100001||d.wr_data_i==0xca100002)){
     check(masked_pending&&d.wr_data_i==0xca100001+timer_handlers,"timer handler order/count");
     ++timer_handlers;
    }else{
    check(d.wr_data_i==0xca000001||d.wr_data_i==0x600dca00||
      (cache_probe&&(d.wr_data_i==0xca000002||d.wr_data_i==0x600dca01))||
      (evict_probe&&(d.wr_data_i==0xca000003||d.wr_data_i==0xca000004||
       d.wr_data_i==0x600dca02||d.wr_data_i==0x600dca03)),"CPU failure marker");
    if(d.wr_data_i==0xca000002){
     check(cache_probe&&!updated&&writes==192&&video_reads==8&&input_reads==48&&aw==bcount&&
       !ractive&&!rv&&!wactive&&!bpending&&!bv,"warm frame/drain coverage");
     for(unsigned n=0;n<192;++n){uint32_t pixel=0;std::memcpy(&pixel,video.data()+(n/3)*4,4);
      check(input[n]==((pixel>>((2-n%3)*8))&255),"first physical frame reference");}
     std::memcpy(old_video.data(),video.data(),256);warm_video_reads=video_reads;
     for(unsigned n=0;n<64;++n){uint32_t pixel=0;std::memcpy(&pixel,video.data()+n*4,4);
      pixel^=0x00ffffffu;std::memcpy(video.data()+n*4,&pixel,4);}
     updated=true;
     std::cout<<"CAMERA_EXTERNAL_FRAME_UPDATED old_video_AR="<<warm_video_reads<<std::endl;
    }
    if(d.wr_data_i==0x600dca01){
     check(cache_probe&&updated&&writes==384&&input_reads==96&&video_reads==warm_video_reads&&
       aw==bcount&&!wactive&&!bpending&&!bv,"stale frame/drain coverage");
     for(unsigned n=0;n<192;++n){uint32_t old_pixel=0,new_pixel=0;
      std::memcpy(&old_pixel,old_video.data()+(n/3)*4,4);
      std::memcpy(&new_pixel,video.data()+(n/3)*4,4);
      check(input[n]==((old_pixel>>((2-n%3)*8))&255),"expected stale bytes not reproduced");
      check(input[n]!=((new_pixel>>((2-n%3)*8))&255),"external update must change every output byte");}
     for(unsigned n=192;n<input.size();++n)check(input[n]==0xa5,"destination guard modified");
     std::cout<<"CAMERA_STALE_FRAME_REPRODUCED pixels=64 stale_bytes=192 second_frame_video_AR=0"
      <<" input_AR="<<input_reads<<" AW/B="<<aw<<"/"<<bcount<<" cycles="<<ui<<std::endl;done=!evict_probe;
    }
    if(d.wr_data_i==0xca000003||d.wr_data_i==0xca000004){
     check(evict_probe&&d.wr_data_i==0xca000003+fresh_frames&&!ractive&&!rv&&
       aw==bcount&&!wactive&&!bpending&&!bv,"eviction start/drain/generation");
     if(fresh_frames){
      for(unsigned n=0;n<64;++n){uint32_t pixel=0;std::memcpy(&pixel,video.data()+n*4,4);
       pixel^=0x005a6bc7u;std::memcpy(video.data()+n*4,&pixel,4);}
     }
     warm_video_reads=video_reads;
    }
    if(d.wr_data_i==0x600dca02||d.wr_data_i==0x600dca03){
     check(evict_probe&&d.wr_data_i==0x600dca02+fresh_frames&&
       writes==192*(3+fresh_frames)&&input_reads==48*(3+fresh_frames)&&
       video_reads==warm_video_reads+8&&aw==bcount&&!wactive&&!bpending&&!bv,
       "fresh frame/physical reads/drain coverage");
     for(unsigned n=0;n<192;++n){uint32_t pixel=0;std::memcpy(&pixel,video.data()+(n/3)*4,4);
      check(input[n]==((pixel>>((2-n%3)*8))&255),"evicted frame independent physical reference");}
     for(unsigned n=192;n<input.size();++n)check(input[n]==0xa5,"destination guard modified");
     ++fresh_frames;
     std::cout<<"CAMERA_EVICT_FRESH_FRAME generation="<<fresh_frames<<" video_AR="<<video_reads
      <<" AW/B="<<aw<<"/"<<bcount<<" cycles="<<ui<<std::endl;
     if(fresh_frames==2){
      if(irq_probe){
       check(timer_handlers==2&&masked_pending&&irq_high_cycles>1000,"masked/preserved interrupt coverage");
       std::cout<<"CAMERA_REAL_CPU_IRQ_EVICTION_PASS handlers="<<timer_handlers
        <<" pending_cycles="<<irq_high_cycles<<" fresh_frames=2 stale_negative=1 bytes=384"<<std::endl;
      }else std::cout<<"CAMERA_REAL_CPU_EVICTION_COPY_PASS fresh_frames=2 stale_negative=1 bytes=384"<<std::endl;
      done=!rtos_probe;
     }
    }
    if(d.wr_data_i==0x600dca00){
     std::cout<<"CAMERA_CPU_COUNTS writes="<<writes<<" video_AR="<<video_reads<<" input_AR="<<input_reads
      <<" AW/B="<<aw<<"/"<<bcount<<" pending="<<bpending<<" bv="<<bv<<" wactive="<<wactive<<std::endl;
     check(writes==192&&video_reads>=64&&input_reads==48&&aw==bcount&&!wactive&&!bpending&&!bv,"CPU copy/readback/drain coverage");
     for(unsigned n=0;n<192;++n){uint32_t pixel=0;std::memcpy(&pixel,video.data()+(n/3)*4,4);
      check(input[n]==((pixel>>((2-n%3)*8))&255),"independent physical RGB byte reference");}
     for(unsigned n=192;n<input.size();++n)check(input[n]==0xa5,"destination guard modified");
     std::cout<<"CAMERA_REAL_CPU_COPY_PASS pixels=64 bytes="<<writes<<" video_AR="<<video_reads
      <<" input_AR="<<input_reads<<" AW/B="<<aw<<"/"<<bcount<<" cycles="<<ui<<std::endl;done=true;
    }
    }
   }
   check(ui<(rtos_probe?2000000u:1000000u),"bounded camera CPU watchdog");
  }
  d.clk=1;++ui;
  }
  if(np)d.npu_clk=1;d.eval();
  uint64_t target=Verilated::time()+2000;
  while(d.eventsPending()&&d.nextTimeSlot()<target){Verilated::timeInc(d.nextTimeSlot()-Verilated::time());d.eval();}
  Verilated::timeInc(target-Verilated::time());time+=2;
 }
};
int main(int argc,char **argv){try{
 Verilated::commandArgs(argc,argv);check(argc>=2,"firmware path required");Bench b;
 b.cache_probe=argc>=3&&std::strcmp(argv[2],"cache_probe")==0;
 b.evict_probe=argc>=3&&std::strcmp(argv[2],"evict_probe")==0;
 b.irq_probe=argc>=3&&std::strcmp(argv[2],"irq_probe")==0;
 b.rtos_probe=argc>=3&&std::strcmp(argv[2],"rtos_probe")==0;
 b.evict_probe=b.evict_probe||b.irq_probe||b.rtos_probe;
 b.cache_probe=b.cache_probe||b.evict_probe;
 std::ifstream f(argv[1],std::ios::binary);check(bool(f),"missing application");
 f.read(reinterpret_cast<char *>(b.priv.data()+0x300000),65536);check(f.gcount()>0,"empty application");
 for(unsigned n=0;n<64;++n){uint32_t pixel=0xab000000u|(((n*37u+1)&255u)<<16)|(((n*73u+2)&255u)<<8)|((n*109u+3)&255u);std::memcpy(b.video.data()+n*4,&pixel,4);}
 while(!b.done)b.step();return 0;
 }catch(const std::exception&e){std::cerr<<"CAMERA_CPU_FAIL "<<e.what()<<std::endl;return 1;}}
