// Native execution of the same firmware helper, with observable mock MMIO.
#include <array>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

static std::vector<std::array<uint32_t,6>> records;
static std::vector<std::pair<unsigned,uint32_t>> writes;
static unsigned selected,count,initial_status,fault,reports;
static uint32_t clock_value,frame_id=1;
static bool post_done,committed,fenced,quiet;
static void check(bool ok,const char *message){if(!ok)throw std::runtime_error(message);}
static uint32_t osd_ticks(){clock_value+=10000000;return clock_value;}
static void osd_fence(){fenced=true;}
static uint32_t osd_read(unsigned address){
 switch(address){
  case 0x600:return post_done?2:0;
  case 0x680:return count;
  case 0x0b8:return frame_id;
  case 0x700:return committed?(fault==1?4:fault==2?1:0):initial_status;
  case 0x728:return committed?frame_id:0;
  case 0x72c:return committed?(fault==3?0:1):0;
  default:check(address>=0x684&&address<=0x698&&selected<records.size(),"bad detection read");
          return records.at(selected).at((address-0x684)/4);
 }
}
static void osd_write(unsigned address,uint32_t value){
 writes.emplace_back(address,value);
 if(address==0x650)selected=value;
 if(address==0x700&&value==2){check(fenced,"missing fence before commit");committed=true;}
}
static void osd_record(unsigned index,const uint32_t *words){
 ++reports;
 if(!quiet){std::printf("N74_DETECTION index=%08x",index);for(unsigned i=0;i<6;++i)std::printf(" word=%08x",words[i]);std::printf("\n");}
}
static void osd_committed(uint32_t id,uint32_t generation,uint32_t boxes){
 check(id==frame_id&&generation==1&&boxes==count,"bad committed metadata");
 if(!quiet)std::printf("N74_OSD id=%08x generation=%08x count=%08x status=00000000\n",id,generation,boxes);
}
#include "npu_target_osd.h"

static void reset(){
 writes.clear();selected=initial_status=fault=reports=0;count=unsigned(records.size());
 clock_value=0xff000000;frame_id=1;post_done=true;committed=fenced=false;quiet=true;
}
static void failure(unsigned expected){
 check(target_submit_osd()==expected,"wrong failure reason");
 if(expected<=3)for(auto w:writes)check(w.first<0x700,"invalid post opened OSD stage");
}
int main(int argc,char **argv){
 try{
  check(argc==3,"detections and output write-trace paths required");
  std::ifstream input(argv[1]);uint32_t value;std::vector<uint32_t> flat;
  while(input>>std::hex>>value)flat.push_back(value);
  check(!flat.empty()&&flat.size()%6==0,"bad reference fixture");
  for(size_t i=0;i<flat.size();i+=6){std::array<uint32_t,6> row{};for(unsigned w=0;w<6;++w)row[w]=flat[i+w];records.push_back(row);}
  check(records.size()<=8,"fixture exceeds OSD");
  reset();count=0;failure(1);
  reset();count=9;failure(1);
  reset();post_done=false;failure(1);
  reset();frame_id=0;failure(1);
  for(unsigned status:{1u,2u,4u}){reset();initial_status=status;failure(2);}
  const auto original=records;
  reset();records[0][0]=records[0][2];failure(3);records=original;
  reset();records[0][2]=641;failure(3);records=original;
  reset();records[0][4]=80u<<16;failure(3);records=original;
  reset();records[0][4]=26213;failure(3);records=original;
  reset();fault=1;failure(4);
  reset();fault=2;failure(5);
  reset();fault=3;failure(5);
  reset();records[0][0]+=1;check(target_submit_osd()==0,"changed actual record rejected");
  bool changed=false;for(auto w:writes)if(w.first==0x710){changed=w.second==records[0][0];break;}
  check(changed,"OSD did not follow changed actual post data");records=original;
  reset();quiet=false;check(target_submit_osd()==0,"valid submission failed");
  check(reports==records.size(),"missing actual detection reports");
  std::ofstream trace(argv[2]);for(auto w:writes)if(w.first>=0x700)trace<<std::hex<<w.first<<' '<<w.second<<'\n';
  check(bool(trace),"trace write failed");
  std::printf("PASS_HELPER negatives=14 changed_actual_record=1 unsigned_timer_wrap=1 boxes=%u\n",count);
 }catch(const std::exception &e){std::fprintf(stderr,"FAIL_HELPER %s\n",e.what());return 1;}
}
