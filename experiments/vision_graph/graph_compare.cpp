#include "Vvision_graph_sim.h"
#include "verilated.h"
#include <array>
#include <cstring>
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
static void check(bool v,const std::string&s){if(!v)throw std::runtime_error(s);}
static std::vector<uint8_t>load(const std::string&p){std::ifstream f(p,std::ios::binary|std::ios::ate);check(bool(f),"missing "+p);auto n=f.tellg();f.seekg(0);std::vector<uint8_t>v(n);f.read((char*)v.data(),n);check(bool(f),"short "+p);return v;}
static Word hexword(std::string s){Word v{};for(unsigned i=0;i<4&&!s.empty();++i){auto n=std::min(size_t(8),s.size());v[i]=std::stoul(s.substr(s.size()-n),nullptr,16);s.resize(s.size()-n);}check(s.empty(),"hex overflow");return v;}
static uint32_t crc(const uint8_t*p,size_t n){uint32_t z=~0u;for(size_t i=0;i<n;++i){z^=p[i];for(unsigned b=0;b<8;++b)z=(z>>1)^((z&1)?0xedb88320u:0);}return ~z;}
struct Op{unsigned id,kind,h,w,cin,cout,dst,bytes,gold,raw,quant,products;};
struct Bench {
 Vvision_graph_sim d;std::vector<uint8_t>mem,valid,gold,raw,quant,seen,written;
 std::vector<Op>ops;std::map<unsigned,unsigned>rh,wh;
 uint64_t cyc=0,rb=0,wb=0,ar=0,aw=0,br=0,postrb=0,postar=0,observed=0;
 unsigned ra=0,rleft=0,wa=0,wleft=0,bd=0,pa=0,pleft=0,current=0;
 bool ractive=false,wactive=false,bpending=false,pactive=false,rs=false,cs=false,ws=false,ps=false;
 unsigned hr=0,hn=0,hw=0,hwn=0,hpa=0,hpn=0;Word held{};bool hl=false;
 Bench():mem(0x8000000,0),valid(mem.size()/16,0){}
 void init(const std::string&root,const std::string&data){
  gold=load(data+"/connected_reference.bin");raw=load(data+"/full_raw_int32.bin");quant=load(data+"/full_quant_reference.bin");
  std::ifstream f(root+"/ops.hex");check(bool(f),"missing ops");std::string s;
  while(std::getline(f,s)){std::istringstream q(s);Op o{};unsigned*v=&o.id;for(unsigned i=0;i<12;++i)check(bool(q>>std::hex>>v[i]),"bad op");ops.push_back(o);}check(ops.size()==74,"op count");
  std::ifstream ranges(root+"/static_ranges.hex");unsigned a,n;while(ranges>>std::hex>>a>>n){check(a+n<=mem.size()&&a>=0x4000000,"invalid static range");for(unsigned i=a;i<a+n;i+=16)valid[i/16]=1;}
  std::ifstream model(data+"/connected_model.hex");check(bool(model),"missing model");std::string addr,v;unsigned loaded=0,skipped=0;
  while(model>>addr>>v){a=std::stoul(addr,nullptr,16);if(a<mem.size()&&valid[a/16]){auto w=hexword(v);std::memcpy(mem.data()+a,w.data(),16);loaded+=16;}else skipped+=16;}
  check(loaded>1000000,"missing static payload");
  std::memcpy(mem.data()+0x400000,gold.data(),6553600);for(a=0x400000;a<0x400000+6553600;a+=16)valid[a/16]=1;
  std::cout<<"GRAPH_SIM_ONLY_INIT input_bytes=6553600 static_sparse_bytes="<<loaded<<" skipped_nonstatic_bytes="<<skipped<<" intermediate_preload=0\n";
  d.reset=1;d.cmd_valid=0;d.post_cmd=0;d.post_cfg_wr=0;d.post_heads=0;for(unsigned i=0;i<6;++i)tick();d.reset=0;tick();
 }
 void tick(){
  d.clock=0;d.eval();d.rd_cmd_ready=!ractive&&cyc%7!=0;d.rd_valid=ractive&&cyc%5!=0;
  if(d.rd_valid){check(ra+16<=mem.size()&&valid[ra/16],"read-before-producer op="+std::to_string(current)+" addr="+std::to_string(ra));std::memcpy(d.rd_data.data(),mem.data()+ra,16);}
  d.rd_last=rleft==1;d.rd_error=0;d.wr_cmd_ready=!wactive&&!bpending&&cyc%11!=0;d.wr_ready=wactive&&cyc%4!=0;d.wr_rsp_valid=bpending&&bd==0;d.wr_rsp_error=0;
  d.post_rd_cmd_ready=!pactive&&cyc%7!=0;d.post_rd_valid=pactive&&cyc%5!=0;d.post_rd_last=pleft==8;d.post_rd_error=0;
  if(d.post_rd_valid){check(pa+8<=mem.size()&&valid[pa/16],"post read-before-producer");std::memcpy(&d.post_rd_data,mem.data()+pa,8);}d.eval();
  if(!d.reset){
   check(!rs||(d.rd_cmd&&d.rd_addr==hr&&d.rd_words==hn),"AR unstable");check(!cs||(d.wr_cmd&&d.wr_addr==hw&&d.wr_words==hwn),"AW unstable");
   Word out{};std::memcpy(out.data(),d.wr_data.data(),16);check(!ws||(d.wr_valid&&out==held&&d.wr_last==hl),"W unstable");
   check(!ps||(d.post_rd_cmd&&d.post_rd_addr==hpa&&d.post_rd_bytes==hpn),"post command unstable");
   rs=d.rd_cmd&&!d.rd_cmd_ready;hr=d.rd_addr;hn=d.rd_words;cs=d.wr_cmd&&!d.wr_cmd_ready;hw=d.wr_addr;hwn=d.wr_words;ws=d.wr_valid&&!d.wr_ready;held=out;hl=d.wr_last;
   ps=d.post_rd_cmd&&!d.post_rd_cmd_ready;hpa=d.post_rd_addr;hpn=d.post_rd_bytes;
   check(!d.done||(!ractive&&!wactive&&!bpending&&aw==br),"done before Fence/B");
   if(d.obs_valid){
    const auto&o=ops.at(current);check(d.obs_op==current&&o.kind==1,"wrong obs owner");unsigned p=d.obs_pixel,y=p/o.w,x=p%o.w,g=d.obs_group;
    check(y<o.h&&g*16<o.cout,"obs range");unsigned off=(((g*(o.h/4)+y/4)*(o.w/4)+x/4)*16+(y%4)*4+x%4)*16;
    check(off+16<=o.bytes&&!seen[off/16],"duplicate obs");seen[off/16]=1;
    const uint8_t*q=o.quant==0xffffffffu?gold.data()+o.gold+off:quant.data()+o.quant+off;
    if(std::memcmp(d.obs_raw.data(),raw.data()+4*(o.raw+off),64)||std::memcmp(d.obs_quant.data(),q,16)||std::memcmp(d.obs_activated.data(),gold.data()+o.gold+off,16))
     throw std::runtime_error("RAW_QUANT_ACT op="+std::to_string(current)+" group="+std::to_string(g)+" pixel="+std::to_string(p));
    ++observed;
   }
   if(d.rd_cmd&&d.rd_cmd_ready){check(!ractive&&d.rd_words&&!(d.rd_addr&15)&&((d.rd_addr&4095)+d.rd_words*16<=4096),"read burst");ractive=true;ra=d.rd_addr;rleft=d.rd_words;++ar;++rh[d.rd_words];}
   if(d.rd_valid&&d.rd_ready){ra+=16;rb+=16;if(!--rleft)ractive=false;}
   if(d.wr_cmd&&d.wr_cmd_ready){check(!wactive&&!bpending&&d.wr_words&&!(d.wr_addr&15)&&((d.wr_addr&4095)+d.wr_words*16<=4096),"write burst");wactive=true;wa=d.wr_addr;wleft=d.wr_words;++aw;++wh[d.wr_words];}
   if(d.wr_valid&&d.wr_ready){
    const auto&o=ops.at(current);check(wactive&&d.wr_last==(wleft==1)&&wa>=o.dst&&wa+16<=o.dst+o.bytes,"write owner/range");unsigned off=wa-o.dst;
    check(!written[off/16],"duplicate write");check(!std::memcmp(out.data(),gold.data()+o.gold+off,16),"DDR_NUMERIC op="+std::to_string(current)+" off="+std::to_string(off));
    std::memcpy(mem.data()+wa,out.data(),16);valid[wa/16]=1;written[off/16]=1;wa+=16;wb+=16;if(!--wleft){wactive=false;bpending=true;bd=9;}
   }
   if(d.wr_rsp_valid&&d.wr_rsp_ready){bpending=false;++br;}else if(bpending&&bd)--bd;
   if(d.post_rd_cmd&&d.post_rd_cmd_ready){check(!pactive&&d.post_rd_bytes&&!(d.post_rd_bytes&7),"post read size");pactive=true;pa=d.post_rd_addr;pleft=d.post_rd_bytes;++postar;}
   if(d.post_rd_valid&&d.post_rd_ready){pa+=8;postrb+=8;pleft-=8;if(!pleft)pactive=false;}
  }
  d.clock=1;d.eval();++cyc;
 }
 void run(unsigned op){
  current=op;const auto&o=ops.at(op);seen.assign(o.bytes/16,0);written.assign(o.bytes/16,0);
  auto start=cyc,r0=rb,w0=wb,a0=ar,c0=aw,b0=br,n0=observed;
  check(d.cmd_ready,"command not ready");d.cmd_op=op;d.cmd_valid=1;tick();d.cmd_valid=0;
  while(!d.done&&!d.error&&cyc-start<10000000)tick();
  check(d.done&&!d.error,"completion op="+std::to_string(op)+" code="+std::to_string(d.error_code));
  check(wb-w0==o.bytes,"output byte count");for(auto v:written)check(v,"missing output");
  if(o.kind==1){for(auto v:seen)check(v,"missing raw");check(observed-n0==o.bytes/16,"raw count");}
  check(crc(mem.data()+o.dst,o.bytes)==crc(gold.data()+o.gold,o.bytes),"output CRC");
  std::cout<<"GRAPH_OP_PASS op="<<op<<" kind="<<o.kind<<" cycles="<<cyc-start<<" read_bytes="<<rb-r0<<" write_bytes="<<wb-w0<<" AR="<<ar-a0<<" AW="<<aw-c0<<" B="<<br-b0<<" raw_words="<<observed-n0<<" CRC="<<std::hex<<crc(mem.data()+o.dst,o.bytes)<<std::dec<<std::endl;
  tick();tick();
 }
 void cfg(unsigned a,unsigned v){d.post_cfg_wr=1;d.post_cfg_addr=a;d.post_cfg_data=v;tick();d.post_cfg_wr=0;tick();}
 unsigned reg(unsigned a){d.post_cfg_rd_addr=a;tick();tick();return d.post_cfg_read;}
 void post(const std::string&root){
  d.post_heads=7;std::ifstream f(root+"/post_cfg.hex");unsigned a,v;while(f>>std::hex>>a>>v)cfg(a,v);
  check(d.post_ready,"post not ready");d.post_cmd=1;tick();d.post_cmd=0;auto start=cyc;
  while(!d.post_done&&cyc-start<3000000)tick();check(d.post_done&&!pactive&&!(reg(0x600)&4),"post completion/error");
  std::ifstream e(root+"/post_expected.hex");while(e>>std::hex>>a>>v)check(reg(a)==v,"post register "+std::to_string(a));
  std::ifstream records(root+"/detections.hex");unsigned index=0;while(records>>std::hex>>v){cfg(0x650,index);check(reg(0x684)==v,"post x1");for(a=0x688;a<=0x698;a+=4){check(bool(records>>std::hex>>v),"bad detection oracle");check(reg(a)==v,"post detection "+std::to_string(index)+" reg="+std::to_string(a));}std::cout<<"GRAPH_DETECTION_PASS record="<<index<<"\n";++index;}check(index==4,"post count");
  std::cout<<"GRAPH_POST_PASS positions=8400 candidates=28 detections=4 cycles="<<cyc-start<<" read_bytes="<<postrb<<" AR="<<postar<<"\n";
 }
};
int main(int argc,char**argv){try{Verilated::commandArgs(argc,argv);check(argc==3,"paths required");Bench b;b.init(argv[1],argv[2]);for(unsigned i=0;i<74;++i)b.run(i);b.post(argv[1]);
 std::cout<<"GRAPH_FULL74_PASS ops=74 conv=63 detections=4 cycles="<<b.cyc<<" read_bytes="<<b.rb<<" write_bytes="<<b.wb<<" AR="<<b.ar<<" AW="<<b.aw<<" B="<<b.br<<" raw_words="<<b.observed<<" post_read_bytes="<<b.postrb<<"\n";
 for(auto&v:b.rh)std::cout<<"GRAPH_READ_BURST words="<<v.first<<" count="<<v.second<<"\n";for(auto&v:b.wh)std::cout<<"GRAPH_WRITE_BURST words="<<v.first<<" count="<<v.second<<"\n";
 return 0;}catch(const std::exception&e){std::cerr<<"GRAPH_FAIL "<<e.what()<<std::endl;return 1;}}
