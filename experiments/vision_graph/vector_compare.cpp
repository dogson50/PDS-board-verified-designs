#include "Vvision_vector_ops.h"
#include "verilated.h"
#include <array>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
using Word=std::array<uint32_t,4>;
static void check(bool b,const std::string&s){if(!b)throw std::runtime_error(s);}
static Word wide(std::string s){Word v{};for(unsigned i=0;i<4&&!s.empty();++i){auto n=std::min(size_t(8),s.size());v[i]=std::stoul(s.substr(s.size()-n),nullptr,16);s.resize(s.size()-n);}check(s.empty(),"wide overflow");return v;}
static uint32_t crc(uint32_t z,const Word&w){for(unsigned j=0;j<16;++j){z^=w[j/4]>>(8*(j%4))&255;for(unsigned b=0;b<8;++b)z=(z>>1)^((z&1)?0xedb88320u:0);}return z;}
struct Bench {
 Vvision_vector_ops d;std::map<uint32_t,Word>mem,expected;std::set<uint32_t>written;
 unsigned cycle=0,ra=0,rleft=0,wa=0,wleft=0,delay=0,rb=0,wb=0,ar=0,aw=0,br=0,fault=0,id=0;
 bool ractive=false,wactive=false,bpending=false,injected=false,rs=false,cs=false,ws=false;
 unsigned hr=0,hn=0,hw=0,hwn=0;Word held{};bool hl=false;
 void tick(){
  d.clock=0;d.eval();d.rd_cmd_ready=!ractive&&cycle%7!=0;d.rd_valid=ractive&&cycle%5!=0;
  check(!d.rd_valid||mem.count(ra),"uninitialized read address="+std::to_string(ra));
  Word v=mem.count(ra)?mem.at(ra):Word{};for(unsigned i=0;i<4;++i)d.rd_data[i]=v[i];
  d.rd_last=rleft==1||(fault==4&&!injected&&d.rd_valid);d.rd_error=fault==1&&!injected&&d.rd_valid;
  d.wr_cmd_ready=!wactive&&!bpending&&cycle%11!=0;d.wr_ready=wactive&&cycle%4!=0;
  d.wr_rsp_valid=bpending&&delay==0&&fault!=5;d.wr_rsp_error=fault==2;d.eval();
  if(!d.reset){
   check(!rs||(d.rd_cmd&&d.rd_addr==hr&&d.rd_words==hn),"read command unstable");
   check(!cs||(d.wr_cmd&&d.wr_addr==hw&&d.wr_words==hwn),"write command unstable");
   Word out{};for(unsigned i=0;i<4;++i)out[i]=d.wr_data[i];
   check(!ws||(d.wr_valid&&out==held&&d.wr_last==hl),"write data unstable");
   rs=d.rd_cmd&&!d.rd_cmd_ready;hr=d.rd_addr;hn=d.rd_words;cs=d.wr_cmd&&!d.wr_cmd_ready;hw=d.wr_addr;hwn=d.wr_words;
   ws=d.wr_valid&&!d.wr_ready;held=out;hl=d.wr_last;
   check(!d.done||(!ractive&&!wactive&&!bpending&&aw==br),"done before response");
   if(d.rd_cmd&&d.rd_cmd_ready){check(!ractive&&d.rd_words&&((d.rd_addr&4095)+d.rd_words*16<=4096),"read burst");ractive=true;ra=d.rd_addr;rleft=d.rd_words;++ar;}
   if(d.rd_valid&&d.rd_ready){if(d.rd_error||fault==4)injected=true;rb+=16;ra+=16;if(--rleft==0)ractive=false;}
   if(d.wr_cmd&&d.wr_cmd_ready){check(!wactive&&!bpending&&d.wr_words&&((d.wr_addr&4095)+d.wr_words*16<=4096),"write burst");wactive=true;wa=d.wr_addr;wleft=d.wr_words;++aw;}
   if(d.wr_valid&&d.wr_ready){check(wactive&&d.wr_last==(wleft==1)&&!written.count(wa),"write order");check(expected.count(wa)&&out==expected.at(wa),"numeric id="+std::to_string(id)+" addr="+std::to_string(wa));mem[wa]=out;written.insert(wa);wb+=16;wa+=16;if(--wleft==0){wactive=false;bpending=true;delay=9;}}
   if(d.wr_rsp_valid&&d.wr_rsp_ready){bpending=false;++br;}else if(bpending&&delay)--delay;
  }
  d.clock=1;d.eval();++cycle;
 }
 void reset(){d.reset=1;d.cmd_valid=0;ractive=wactive=bpending=injected=rs=cs=ws=false;cycle=rb=wb=ar=aw=br=0;written.clear();for(unsigned i=0;i<5;++i)tick();d.reset=0;tick();}
 void run(const std::string&root,const std::array<unsigned,13>&c){
  id=c[0];fault=c[11];d.cfg_kind=c[1];d.cfg_h=c[2];d.cfg_w=c[3];d.cfg_src_w=c[4];d.cfg_a=c[5];d.cfg_b=c[6];d.cfg_dst=c[7];d.cfg_bytes=c[8];
  mem.clear();expected.clear();std::ifstream f(root+"/vector_data_"+std::to_string(c[9])+".hex");std::string a,v;check(bool(f),"missing data");while(f>>a>>v)mem[std::stoul(a,nullptr,16)]=wide(v);
  std::ifstream e(root+"/vector_expect_"+std::to_string(c[9])+".hex");check(bool(e),"missing oracle");while(e>>a>>v)expected[std::stoul(a,nullptr,16)]=wide(v);
  reset();d.cmd_valid=1;tick();d.cmd_valid=0;
  if(c[12]){while(cycle<c[12])tick();reset();d.cmd_valid=1;tick();d.cmd_valid=0;}
  while(!d.done&&!d.error&&cycle<600000)tick();
  if(fault){unsigned code=fault==1?2:fault==2?4:fault==3?1:fault==4?3:5;check(d.error&&!d.done&&d.error_code==code,"expected error id="+std::to_string(id));for(unsigned j=0;j<4;++j){tick();check(!d.done,"error became done");}std::cout<<"VECTOR_NEGATIVE_PASS id="<<id<<" error="<<code<<"\n";}
  else {check(d.done&&!d.error&&written.size()==expected.size()&&rb==d.read_bytes&&wb==d.write_bytes&&br==aw,"completion id="+std::to_string(id));uint32_t z=~0u;for(auto&p:expected){check(written.count(p.first)&&mem.at(p.first)==p.second,"DDR compare");z=crc(z,mem.at(p.first));}std::cout<<"VECTOR_CASE_PASS id="<<id<<" cycles="<<d.cycles<<" read_bytes="<<rb<<" write_bytes="<<wb<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<" CRC="<<std::hex<<~z<<std::dec<<"\n";}
 }
};
int main(int argc,char**argv){try{Verilated::commandArgs(argc,argv);check(argc==2,"fixtures required");Bench b;std::ifstream f(std::string(argv[1])+"/vector_cases.hex");check(bool(f),"missing cases");std::string s;unsigned n=0;while(std::getline(f,s)){std::istringstream line(s);std::array<unsigned,13>c{};for(auto&v:c)check(bool(line>>std::hex>>v),"bad case");b.run(argv[1],c);++n;}check(n==22,"missing cases");std::cout<<"VECTOR_DIRECTED_PASS cases="<<n<<"\n";return 0;}catch(const std::exception&e){std::cerr<<"VECTOR_FAIL "<<e.what()<<"\n";return 1;}}
