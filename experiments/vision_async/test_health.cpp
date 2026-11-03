#include <array>
#include <cassert>
#include <cstdint>
#include <iostream>
#include <string>

static std::array<uint32_t,1024> mmio{};
#define NPU(a) mmio.at((a)/4)
static std::string message;
static void text(const char *v){message+=v;}
static void hex(uint32_t v){for(int s=28;s>=0;s-=4)message+="0123456789abcdef"[(v>>s)&15];}
[[noreturn]] static void fail(uint32_t code){throw code;}
#ifdef ASYNC_RAW_FCS_PACKET_GATE
static uint32_t clock_tick;
static uint32_t ticks(){return clock_tick+=1000000;}
#endif
#include "async_health.h"

static void reset(){
 mmio.fill(0);message.clear();NPU(0x804)=2;NPU(0x80c)=15;async_health(1);
}
static void fatal(){
 try{async_health(0);assert(false);}catch(uint32_t code){assert(code==0x7953);}
 assert(message.find("N74_INPUT_FAULT")!=std::string::npos);
}
#ifdef ASYNC_RAW_FCS_PACKET_GATE
static void drop(unsigned raw,unsigned staged,unsigned packets){
 NPU(0x91c)=raw;NPU(0x920)=staged;NPU(0x918)=staged;NPU(0xa58)=packets;
 NPU(0xa0c)=9;NPU(0xa14)=8;NPU(0xb0c)=8;NPU(0xa20)=1;NPU(0xb14)=1;
 NPU(0xa4c)=8;
}
#endif
int main(){
 reset();async_health(0);
 for(uint32_t a:async_fault_registers){
  reset();NPU(a)=1;fatal();
 }
 for(uint32_t status:{0x80000000u,0x40000000u}){reset();NPU(0xa5c)=status;fatal();}
 reset();NPU(0xa5c)=0x20000011;async_health(0);
#ifdef ASYNC_RAW_FCS_PACKET_GATE
 for(auto counts:{std::array<unsigned,3>{1,0,1},{0,1,1},{1,1,1},{2,1,2}}){
  reset();drop(counts[0],counts[1],counts[2]);async_health(0);
  assert(message.find("N74_RECOVERABLE_PACKET_DROP")!=std::string::npos);
  message.clear();async_health(0);assert(message.empty());
 }
 reset();drop(2,1,2);NPU(0xa0c)=39;NPU(0xa14)=37;NPU(0xb0c)=37;
 NPU(0xa20)=NPU(0xb14)=2;async_health(0); // Actual held R5 relation.
 reset();drop(1,0,1);NPU(0xa0c)=10;NPU(0xa50)=0x40;async_health(0); // One live good frame.
 for(uint32_t a:{0x914,0x924,0x928,0xa1c,0xa28,0xb10,0xb24,0xb2c}){
  reset();drop(1,1,1);NPU(a)=1;fatal();
 }
 reset();drop(1,0,0);fatal(); // Raw CRC without actual veto/filter.
 reset();drop(0,1,0);fatal(); // Staged CRC without actual filter.
 reset();drop(1,0,2);fatal(); // Unexplained filtered packet.
 reset();drop(0,1,1);NPU(0x918)=0;fatal();
 reset();drop(1,0,1);NPU(0xb14)=0;fatal(); // Missing drain ACK.
 reset();drop(1,0,1);NPU(0xa20)=2;fatal();
 reset();drop(1,0,1);NPU(0xb0c)=9;fatal(); // Partial/extra commit.
 reset();drop(1,0,1);NPU(0xa50)=0x80;fatal(); // Abort pending.
 reset();drop(1,0,1);NPU(0xa0c)=10;fatal(); // Unaccounted live frame.
 reset();async_rx_metrics();
#endif
 reset();NPU(0x804)=3;
 try{async_health(0);assert(false);}catch(uint32_t code){assert(code==0x7952);}
 std::cout<<"PASS_HOST_MMIO_FIXTURE_ONLY raw/staged/both CRC veto+abort recovery;unpaired/RX_ER/malformed/slot/CDC/partial/AXI/missingACK remain fatal;board_access=0\n";
}
