#include "Vvision_rowtile.h"
#include "verilated.h"
#include <array>
#include <cstdint>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

using Word=std::array<uint32_t,4>;
struct Expected {std::array<uint32_t,16> raw;Word quant,act;};
static void require(bool v,const std::string &s){if(!v)throw std::runtime_error(s);}
template<size_t N> std::array<uint32_t,N> hexwide(std::string s){
 std::array<uint32_t,N> v{};for(size_t i=0;i<N&&!s.empty();++i){
  size_t n=s.size()>8?8:s.size();v[i]=std::stoul(s.substr(s.size()-n),nullptr,16);s.resize(s.size()-n);
 }require(s.empty(),"wide fixture overflow");return v;
}
template<size_t N,class T> bool equals(const T &port,const std::array<uint32_t,N>&v){
 for(size_t i=0;i<N;++i)if(port[i]!=v[i])return false;return true;
}
static uint32_t crcword(uint32_t z,const Word &w){
 for(unsigned j=0;j<16;++j){z^=(w[j/4]>>(8*(j%4)))&255;
  for(unsigned b=0;b<8;++b)z=(z>>1)^((z&1)?0xedb88320u:0);
 }return z;
}
struct Bench {
 Vvision_rowtile d;
 std::map<uint32_t,Word> mem;
 std::map<uint32_t,Expected> expected;
 std::set<uint32_t> seen,written;
 std::map<unsigned,unsigned> rh,wh;
 unsigned cyc=0,ra=0,rleft=0,wa=0,wleft=0,bd=0,observed=0,rb=0,wb=0,rc=0,wc=0,bc=0;
 unsigned id=0,fault=0;
 bool ractive=false,wactive=false,bpending=false,injected=false,rcs=false,wcs=false,ws=false;
 uint32_t hrca=0,hwca=0;unsigned hrcn=0,hwcn=0;Word held{};bool heldlast=false;
 Bench(){d.clock=0;d.reset=1;d.cmd_valid=0;d.eval();}
 void tick(){
  d.clock=0;d.eval();
  d.rd_cmd_ready=!ractive&&cyc%7!=0;d.rd_valid=ractive&&cyc%5!=0;
  Word data=mem.count(ra)?mem[ra]:Word{};
  for(unsigned i=0;i<4;++i)d.rd_data[i]=data[i];
  d.rd_last=rleft==1||(fault==4&&!injected&&d.rd_valid);d.rd_error=d.rd_valid&&fault==1&&!injected;
  d.wr_cmd_ready=!wactive&&!bpending&&cyc%11!=0;
  d.wr_ready=wactive&&cyc%4!=0;d.wr_rsp_valid=bpending&&bd==0&&fault!=5;d.wr_rsp_error=fault==2;
  d.eval();
  if(!d.reset){
   require(!rcs||(d.rd_cmd&&d.rd_addr==hrca&&d.rd_words==hrcn),"read command unstable");
   require(!wcs||(d.wr_cmd&&d.wr_addr==hwca&&d.wr_words==hwcn),"write command unstable");
   require(!ws||(d.wr_valid&&equals(d.wr_data,held)&&d.wr_last==heldlast),"write payload unstable");
   rcs=d.rd_cmd&&!d.rd_cmd_ready;hrca=d.rd_addr;hrcn=d.rd_words;
   wcs=d.wr_cmd&&!d.wr_cmd_ready;hwca=d.wr_addr;hwcn=d.wr_words;
   ws=d.wr_valid&&!d.wr_ready;for(unsigned i=0;i<4;++i)held[i]=d.wr_data[i];heldlast=d.wr_last;
   require(!d.done||(!ractive&&!wactive&&!bpending&&bc==wc),"premature done before response");
   if(d.obs_valid){
    unsigned p=d.obs_pixel;require(expected.count(p)&&!seen.count(p),"unexpected/duplicate pixel");
    auto &e=expected[p];
    require(equals(d.obs_raw,e.raw)&&equals(d.obs_quant,e.quant)&&equals(d.obs_activated,e.act),
      "numerical mismatch case="+std::to_string(id)+" pixel="+std::to_string(p));
    seen.insert(p);++observed;
   }
   if(d.rd_cmd&&d.rd_cmd_ready){
    require(!ractive&&d.rd_words&&((d.rd_addr&4095)+d.rd_words*16<=4096),"illegal read burst");
    ractive=true;ra=d.rd_addr;rleft=d.rd_words;++rc;++rh[d.rd_words];
   }
   if(d.rd_valid&&d.rd_ready){if(d.rd_error||fault==4)injected=true;rb+=16;ra+=16;if(--rleft==0||d.rd_last)ractive=false;}
   if(d.wr_cmd&&d.wr_cmd_ready){
    require(!wactive&&!bpending&&d.wr_words&&((d.wr_addr&4095)+d.wr_words*16<=4096),"illegal write burst");
    wactive=true;wa=d.wr_addr;wleft=d.wr_words;++wc;++wh[d.wr_words];
   }
   if(d.wr_valid&&d.wr_ready){
    require(wactive&&d.wr_last==(wleft==1)&&!written.count(wa),"write order");
    unsigned off=(wa-d.cfg_dst)/16;
    unsigned x=((off/16)*4+off%4)%d.cfg_ow,y=off%16/4+(off/(d.cfg_ow*4))*4;
    unsigned p=y*d.cfg_ow+x;
    require(expected.count(p)&&equals(d.wr_data,expected[p].act),"DDR byte mismatch");
    Word v{};for(unsigned i=0;i<4;++i)v[i]=d.wr_data[i];mem[wa]=v;written.insert(wa);wb+=16;wa+=16;
    if(--wleft==0){wactive=false;bpending=true;bd=9;}
   }
   if(d.wr_rsp_valid&&d.wr_rsp_ready){bpending=false;++bc;}
   else if(bpending&&bd)--bd;
  }else rcs=wcs=ws=false;
  d.clock=1;d.eval();++cyc;
 }
 void initialize(){
  d.reset=1;d.cmd_valid=0;ractive=wactive=bpending=injected=rcs=wcs=ws=false;
  observed=rb=wb=rc=wc=bc=cyc=0;seen.clear();written.clear();rh.clear();wh.clear();
  for(unsigned i=0;i<5;++i)tick();d.reset=0;tick();
 }
 void run(const std::string&root,const std::array<unsigned,22>&c){
  id=c[0];fault=c[19];unsigned f=c[1];
  d.cfg_h=c[2];d.cfg_w=c[3];d.cfg_oh=c[4];d.cfg_ow=c[5];d.cfg_cin=c[6];d.cfg_n=c[7];
  d.cfg_kernel3=c[8];d.cfg_stride2=c[9];d.cfg_activation=c[10];d.cfg_shift=c[11];
  d.cfg_group_offset=c[12];d.cfg_y=c[13];d.cfg_rows=c[14];d.cfg_src=c[15];
  d.cfg_weight=c[16];d.cfg_bias=c[17];d.cfg_dst=c[18];d.cfg_compact=c[21];
  mem.clear();expected.clear();
  std::ifstream data(root+"/data_"+std::to_string(f)+".hex");require(bool(data),"missing data");
  std::string a,v,q,act;
  while(data>>a>>v)mem[std::stoul(a,nullptr,16)]=hexwide<4>(v);
  std::ifstream oracle(root+"/expect_"+std::to_string(f)+".hex");require(bool(oracle),"missing oracle");
  while(oracle>>a>>v>>q>>act)expected[std::stoul(a,nullptr,16)]={hexwide<16>(v),hexwide<4>(q),hexwide<4>(act)};
  initialize();d.cmd_valid=1;tick();d.cmd_valid=0;
  if(c[20]){
   while(d.feed_ticks<c[20]&&cyc<100000)tick();require(d.feed_ticks>=c[20],"reset not reached");
   initialize();d.cmd_valid=1;tick();d.cmd_valid=0;
  }
  while(!d.done&&!d.error&&cyc<500000)tick();
  if(fault){
   require(d.error&&!d.done&&d.error_code==(fault==1?2:fault==2?4:fault==4?3:fault==5?5:1),"expected error missing case="+std::to_string(id));
   for(unsigned i=0;i<4;++i){tick();require(!d.done,"error became PASS");}
   std::cout<<"ROWTILE_NEGATIVE_PASS id="<<id<<" error="<<unsigned(d.error_code)<<"\n";
  }else{
   require(d.done&&!d.error&&observed==expected.size()&&wb==d.cfg_rows*d.cfg_ow*16&&bc==wc,
     "completion case="+std::to_string(id)+" observed="+std::to_string(observed)+" cycles="+std::to_string(cyc));
   require(rb==d.read_bytes&&wb==d.write_bytes&&rc==d.read_commands&&wc==d.write_commands,"transaction accounting");
   uint32_t actual=~0u,exp=~0u;
   for(unsigned p=d.cfg_y*d.cfg_ow;p<(d.cfg_y+d.cfg_rows)*d.cfg_ow;++p){
    unsigned y=p/d.cfg_ow,x=p%d.cfg_ow;
    uint32_t addr=d.cfg_dst+((y/4*(d.cfg_ow/4)+x/4)*16+y%4*4+x%4)*16;
    require(written.count(addr),"missing DDR word");actual=crcword(actual,mem[addr]);exp=crcword(exp,expected[p].act);
   }
   require(actual==exp&&d.read_wait&&d.write_wait,"CRC/stall coverage");
   std::cout<<"ROWTILE_CASE_PASS id="<<id<<" cycles="<<d.cycles<<" feed="<<d.feed_ticks
    <<" products="<<d.useful_products<<" read_bytes="<<rb<<" write_bytes="<<wb
    <<" AR="<<rc<<" AW="<<wc<<" B="<<bc<<" CRC="<<std::hex<<std::setw(8)<<std::setfill('0')<<~actual
    <<std::dec<<" read_wait="<<d.read_wait<<" write_wait="<<d.write_wait<<"\n";
   for(auto &v:rh)std::cout<<"ROWTILE_READ_BURST id="<<id<<" words="<<v.first<<" count="<<v.second<<"\n";
   for(auto &v:wh)std::cout<<"ROWTILE_WRITE_BURST id="<<id<<" words="<<v.first<<" count="<<v.second<<"\n";
  }
 }
};
int main(int argc,char**argv){
 try{
  Verilated::commandArgs(argc,argv);require(argc==2,"fixture path required");
  Bench b;std::ifstream cases(std::string(argv[1])+"/cases.hex");require(bool(cases),"missing cases");
  std::string line;unsigned count=0;
  while(std::getline(cases,line)){
   std::istringstream s(line);std::array<unsigned,22>c{};for(auto&v:c)require(bool(s>>std::hex>>v),"bad case");
   b.run(argv[1],c);++count;
  }
  require(count==20,"missing tests");std::cout<<"ROWTILE_DIRECTED_PASS cases="<<count<<"\n";b.d.final();return 0;
 }catch(const std::exception&e){std::cerr<<"ROWTILE_FAIL "<<e.what()<<"\n";return 1;}
}
