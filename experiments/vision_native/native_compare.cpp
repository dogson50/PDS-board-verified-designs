#include "Vvision_native_sim.h"
#include "verilated.h"
#include <array>
#include <cstring>
#include <fstream>
#include <iostream>
#include <map>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>
using Beat=std::array<uint32_t,8>;
static void check(bool v,const std::string&s){if(!v)throw std::runtime_error(s);}
static std::vector<uint8_t>load(const std::string&p){std::ifstream f(p,std::ios::binary|std::ios::ate);check(bool(f),"missing "+p);auto n=f.tellg();f.seekg(0);std::vector<uint8_t>v(n);f.read((char*)v.data(),n);check(bool(f),"short "+p);return v;}
static uint32_t crc(const uint8_t*p,size_t n){uint32_t z=~0u;for(size_t i=0;i<n;++i){z^=p[i];for(unsigned b=0;b<8;++b)z=(z>>1)^((z&1)?0xedb88320u:0);}return ~z;}
static unsigned tileoff(unsigned y,unsigned x,unsigned c,unsigned h,unsigned w){return (((c/16*(h/4)+y/4)*(w/4)+x/4)*16+(y%4)*4+x%4)*16+c%16;}
struct Op{unsigned id,kind,h,w,cin,cout,dst,bytes,gold,raw,quant,products;};
struct Bench{
 Vvision_native_sim d;std::vector<uint8_t>mem,valid,gold,raw,quant,seen,written,preseen,resize;
 std::vector<Op>ops;unsigned fault;uint64_t time=0,ui=0,npu=0,rb=0,wb=0,ar=0,aw=0,br=0,observed=0,products=0;
 unsigned ra=0,rl=0,wa=0,wl=0,btimer=0,current=0,completed=0,written_count=0;bool ractive=false,wactive=false,bpending=false,prechecked=false;
 bool rvalid=false,bvalid=false;Beat rpayload{},heldw{};bool rlast=false,wstall=false,awstall=false,arstall=false;
 unsigned heldstrb=0,heldwa=0,heldra=0,heldwn=0,heldrn=0;bool heldlast=false;uint8_t rresponse=0,bresponse=0;
 std::map<unsigned,unsigned>rh,wh;uint64_t rstalls=0,wstalls=0;
 explicit Bench(unsigned mode):mem(0x8000000,0xa5),valid(mem.size()/16),fault(mode){}
 unsigned address(unsigned a){check(a>=0x10000000&&uint64_t(a)+32<=0x18000000,"AXI address outside native DDR: "+std::to_string(a));return a-0x10000000;}
 void init(const std::string&root,const std::string&data){
  gold=load(data+"/connected_reference.bin");raw=load(data+"/full_raw_int32.bin");quant=load(data+"/full_quant_reference.bin");
  std::ifstream f(root+"/ops.hex");std::string s;while(std::getline(f,s)){std::istringstream q(s);Op o{};unsigned*v=&o.id;for(unsigned i=0;i<12;++i)check(bool(q>>std::hex>>v[i]),"bad op");ops.push_back(o);}check(ops.size()==74,"ops");
  std::ifstream ranges(root+"/static_ranges.hex");unsigned a,n;while(ranges>>std::hex>>a>>n){check(a>=0x4000000&&uint64_t(a)+n<=mem.size(),"static bounds");unsigned begin=a&~31u,end=(a+n+31)&~31u;std::memset(mem.data()+begin,0,end-begin);for(unsigned i=begin;i<end;i+=16)valid[i/16]=1;}
  std::memset(mem.data()+0x2800000,0,2764800);for(a=0x2800000;a<0x2800000+2764800;a+=16)valid[a/16]=1;
  std::ifstream model(data+"/connected_model.hex");check(bool(model),"model");std::string v;unsigned loaded=0,camera=0;while(model>>std::hex>>a>>v){
   if(a<mem.size()&&valid[a/16]){check(v.size()==32,"model word");for(unsigned i=0;i<16;++i)mem[a+i]=std::stoul(v.substr(30-2*i,2),nullptr,16);loaded+=16;if(a>=0x2800000&&a<0x2800000+2764800)camera+=16;}}
  check(loaded>1000000&&camera==2764800,"missing raw/static payload");
  // Independent scalar preprocessing is an oracle only, never copied to DDR.
  resize.resize(640*640*3);for(unsigned y=0;y<640;++y)for(unsigned x=0;x<640;++x)for(unsigned c=0;c<3;++c){
   unsigned p=y>=140&&y<500?mem[0x2800000+((y-140)*2*1280+x*2)*3+c]:114;
   resize[(y*640+x)*3+c]=p;unsigned norm=std::min(127u,(p*128+127)/255);
   check(gold[tileoff(y,x,c,640,640)]==norm,"independent Camera contract differs from frozen input");}
  preseen.assign((6553600+1228800)/16,0);d.rst_n=0;d.npu_rst_n=0;d.wr_valid_i=0;d.rd_valid_i=0;d.wr_rsp_ready_i=1;d.rd_rsp_ready_i=1;
  for(unsigned i=0;i<100;++i)step();d.rst_n=1;d.npu_rst_n=1;for(unsigned i=0;i<100;++i)step();
  std::cout<<"NATIVE_SIM_ONLY_INIT raw_camera=2764800 static_sparse_bytes="<<loaded-camera<<" TILE4_preload=0 intermediate_preload=0 fault="<<fault<<std::endl;
 }
 void check_pre(){
  check(br==aw&&!bpending&&!wactive&&!bvalid,"pre Fence before final B");
  check(!std::memcmp(mem.data()+0x400000,gold.data(),6553600),"native TILE4 mismatch");
  check(!std::memcmp(mem.data()+0x2400000,resize.data(),resize.size()),"native RGB resize mismatch");
  for(auto v:preseen)check(v,"missing pre output");prechecked=true;
  std::cout<<"NATIVE_PREPROCESS_PASS bytes=7782400 AR="<<ar<<" AW="<<aw<<" B="<<br<<" npu_cycles="<<npu<<std::endl;
 }
 void write_beat(){
  check(wactive&&d.wlast==(wl==1),"W owner/last");unsigned addr=wa;Beat value{};std::memcpy(value.data(),d.wdata.data(),32);auto*p=(uint8_t*)value.data();
  for(unsigned i=0;i<32;++i)if(d.wstrb&(1u<<i)){
   unsigned a=addr+i;check(a<mem.size(),"W range");
   if(!prechecked){bool tile=a>=0x400000&&a<0x400000+6553600;bool rgb=a>=0x2400000&&a<0x2400000+1228800;check(tile||rgb,"pre write address");
    check(p[i]==(tile?gold[a-0x400000]:resize[a-0x2400000]),"pre write data addr="+std::to_string(a));
    if(!(a&15)){unsigned off=tile?(a-0x400000)/16:6553600/16+(a-0x2400000)/16;check(!preseen[off],"duplicate pre output");preseen[off]=1;}
   }else{
    const auto&o=ops.at(current);check(a>=o.dst&&a<o.dst+o.bytes,"op write ownership op="+std::to_string(current));
    check(p[i]==gold[o.gold+a-o.dst],"DDR numeric op="+std::to_string(current)+" addr="+std::to_string(a));
    if(!(a&15)){unsigned off=(a-o.dst)/16;check(!written[off],"duplicate output");written[off]=1;++written_count;}
   }
   mem[a]=p[i];valid[a/16]=1;++wb;
  }
  wa+=32;if(!--wl){wactive=false;bpending=true;btimer=17;bresponse=fault==2?2:0;}
 }
 void ui_prepare(){
  d.awready=!wactive&&!bpending&&!bvalid&&ui%5!=1;d.arready=!ractive&&!rvalid&&ui%7!=2;d.wready=wactive&&ui%4!=1;
  if(!rvalid&&ractive&&ui%5!=0){for(unsigned i=0;i<32;++i)check(valid[(ra+i)/16],"read-before-producer addr="+std::to_string(ra+i));std::memcpy(rpayload.data(),mem.data()+ra,32);rvalid=true;rlast=rl==1;rresponse=fault==1?2:0;}
  if(bpending&&!bvalid){if(btimer)--btimer;else bvalid=true;}
  d.rvalid=rvalid;d.rlast=rlast;d.rresp=rresponse;std::memcpy(d.rdata.data(),rpayload.data(),32);d.bvalid=bvalid;d.bresp=bresponse;
 }
 void ui_sample(){
  check(!awstall||(d.awvalid&&d.awaddr==heldwa&&d.awlen==heldwn),"AW unstable");check(!arstall||(d.arvalid&&d.araddr==heldra&&d.arlen==heldrn),"AR unstable");
  Beat w{};std::memcpy(w.data(),d.wdata.data(),32);check(!wstall||(d.wvalid&&w==heldw&&d.wstrb==heldstrb&&d.wlast==heldlast),"W unstable");
  awstall=d.awvalid&&!d.awready;heldwa=d.awaddr;heldwn=d.awlen;arstall=d.arvalid&&!d.arready;heldra=d.araddr;heldrn=d.arlen;
  wstall=d.wvalid&&!d.wready;heldw=w;heldstrb=d.wstrb;heldlast=d.wlast;wstalls+=wstall;rstalls+=rvalid&&!d.rready;
  if(d.awvalid&&d.awready){check(!wactive&&!bpending,"AW overlap");check(!(d.awaddr&31)&&d.awsize==5&&d.awburst==1&&((d.awaddr&4095)+(d.awlen+1)*32<=4096),"AW shape");wactive=true;wa=address(d.awaddr);wl=d.awlen+1;++aw;++wh[wl];}
  if(d.wvalid&&d.wready)write_beat();
  if(bvalid&&d.bready){bvalid=false;bpending=false;++br;}
  if(d.arvalid&&d.arready){check(!ractive&&!rvalid,"AR overlap");check(!(d.araddr&31)&&d.arsize==5&&d.arburst==1&&((d.araddr&4095)+(d.arlen+1)*32<=4096),"AR shape");ractive=true;ra=address(d.araddr);rl=d.arlen+1;++ar;++rh[rl];}
  if(rvalid&&d.rready){rvalid=false;ra+=32;rb+=32;if(!--rl)ractive=false;}
 }
 void npu_sample(){
  products+=d.products;
  if(d.obs_valid){unsigned op=d.obs_op;if(!prechecked)check_pre();check(op==current,"obs owner current="+std::to_string(current)+" obs="+std::to_string(op));const auto&o=ops.at(op);
   unsigned p=d.obs_pixel,y=p/o.w,x=p%o.w,g=d.obs_group,off=tileoff(y,x,g*16,o.h,o.w);check(y<o.h&&g*16<o.cout&&off+16<=o.bytes&&!seen[off/16],"obs range/duplicate");seen[off/16]=1;
   const uint8_t*q=o.quant==0xffffffffu?gold.data()+o.gold+off:quant.data()+o.quant+off;
   check(!std::memcmp(d.obs_raw.data(),raw.data()+4*(o.raw+off),64)&&!std::memcmp(d.obs_quant.data(),q,16)&&!std::memcmp(d.obs_activated.data(),gold.data()+o.gold+off,16),"RAW_QUANT_ACT op="+std::to_string(op)+" pixel="+std::to_string(p));++observed;
  }
 }
 void step(){
  bool up=time%8==0,np=time%20==0;if(time%8==4)d.clk=0;if(time%20==10)d.npu_clk=0;d.eval();
  if(up){d.clk=0;ui_prepare();d.eval();if(d.rst_n)ui_sample();}
  if(np){d.npu_clk=0;d.eval();if(d.npu_rst_n)npu_sample();}
  if(up){d.clk=1;++ui;}if(np){d.npu_clk=1;++npu;}d.eval();time+=2;
 }
 void wait_ui(){auto before=ui;while(ui==before)step();}
 void wr(unsigned a,unsigned v){d.wr_addr_i=a;d.wr_data_i=v;d.wr_valid_i=1;unsigned n=0;do{check(n++<10000,"MMIO W timeout");d.eval();if(time%8==0&&d.wr_ready_o){step();break;}step();}while(true);d.wr_valid_i=0;
  n=0;while(!d.wr_rsp_valid_o){step();check(n++<10000,"MMIO B timeout");}wait_ui();}
 unsigned rd(unsigned a){d.rd_addr_i=a;d.rd_valid_i=1;unsigned n=0;do{check(n++<10000,"MMIO AR timeout");d.eval();if(time%8==0&&d.rd_ready_o){step();break;}step();}while(true);d.rd_valid_i=0;
  n=0;while(!d.rd_rsp_valid_o){step();check(n++<10000,"MMIO R timeout");}unsigned value=d.rd_data_o;wait_ui();return value;}
 void setup_op(unsigned op){current=op;written_count=0;seen.assign(ops[op].bytes/16,0);written.assign(ops[op].bytes/16,0);}
 void finish_op(unsigned op){const auto&o=ops[op];for(auto v:written)check(v,"missing output op="+std::to_string(op));if(o.kind==1)for(auto v:seen)check(v,"missing raw op="+std::to_string(op));
  check(crc(mem.data()+o.dst,o.bytes)==crc(gold.data()+o.gold,o.bytes),"output CRC");++completed;
  std::cout<<"NATIVE_OP_PASS op="<<op<<" npu_cycle="<<npu<<" CRC="<<std::hex<<crc(mem.data()+o.dst,o.bytes)<<std::dec<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<std::endl;}
 void until(unsigned mask){auto begin=npu;while(true){unsigned status=rd(4);check(!(status&8),"endpoint error status="+std::to_string(status)+" op="+std::to_string(current));if(status&mask)break;for(unsigned i=0;i<200;++i)step();check(npu-begin<12000000,"op timeout "+std::to_string(current));}}
 void run(const std::string&root){
  check(rd(0)==0x50313701&&rd(0x40)==256,"native version/capacity");setup_op(0);wr(8,1);
  if(fault){auto start=npu;while(!d.protocol_error&&npu-start<3000000)step();check(d.protocol_error&&!d.op0_visible&&!d.op1_visible&&observed==0&&completed==0,"fault must fail closed before op0");check(fault==1?ar>0:br>0,"fault not exercised");std::cout<<"NATIVE_FAULT_PASS mode="<<fault<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<" op0=0\n";return;}
  // Prefix op0 and op1 run consecutively before the old firmware-visible ACK.
  while(true){step();check(!d.protocol_error,"prefix error");if(prechecked&&current==0&&d.obs_valid&&d.obs_op==1){throw std::runtime_error("prefix scoreboard transition missed");}
   if(prechecked&&current==0&&written_count==ops[0].bytes/16&&aw==br&&!bpending){finish_op(0);setup_op(1);}
   if(d.op0_visible)break;check(npu<12000000,"prefix timeout");}
  finish_op(1);check(rd(0x18)==ops[0].products&&rd(0x1c)==ops[1].products&&rd(0x20)==256,"real prefix counters");wr(8,2);until(4);
  std::ifstream cfg(root+"/post_cfg.hex");unsigned a,v;while(cfg>>std::hex>>a>>v)wr(a,v);bool post=false;
  for(unsigned op=2;op<74;++op){setup_op(op);until(64);wr(0x2c,op);wr(8,4);until(32);check(rd(0x30)==op,"completion order");uint64_t mac=rd(0x34)|(uint64_t(rd(0x38))<<32);check(mac==ops[op].products,"real op MAC count");finish_op(op);wr(8,8);if(op==61){wr(0x600,1);post=true;}}
  check(post,"post not submitted");auto start=npu;while(!(rd(0x600)&2)){for(unsigned i=0;i<200;++i)step();check(npu-start<3000000,"post timeout");}check(!(rd(0x600)&4),"post error");
  std::ifstream expected(root+"/post_expected.hex");while(expected>>std::hex>>a>>v)check(rd(a)==v,"post register "+std::to_string(a));
  std::ifstream detections(root+"/detections.hex");unsigned index=0;while(detections>>std::hex>>v){wr(0x650,index);check(rd(0x684)==v,"detection x1");for(a=0x688;a<=0x698;a+=4){check(bool(detections>>std::hex>>v),"oracle detection");check(rd(a)==v,"detection record");}std::cout<<"NATIVE_DETECTION_PASS record="<<index++<<std::endl;}
  check(index==4&&completed==74&&observed==943600&&aw==br&&!bpending&&!wactive&&!ractive&&!rvalid,"final graph/drain coverage");check(d.useful_products==4371456000ull&&products==4371456000ull,"complete MAC count");
  std::cout<<"NATIVE_FULL74_PASS ops=74 conv=63 detections=4 npu_cycles="<<npu<<" ui_cycles="<<ui<<" read_bytes="<<rb<<" write_bytes="<<wb<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<" raw_words="<<observed<<" products="<<products<<" W_stalls="<<wstalls<<" R_stalls="<<rstalls<<std::endl;
  for(auto&v:rh)std::cout<<"NATIVE_READ_BURST beats="<<v.first<<" count="<<v.second<<"\n";for(auto&v:wh)std::cout<<"NATIVE_WRITE_BURST beats="<<v.first<<" count="<<v.second<<"\n";
 }
};
int main(int argc,char**argv){try{Verilated::commandArgs(argc,argv);check(argc==4,"paths/mode required");Bench b(std::stoul(argv[3]));b.init(argv[1],argv[2]);b.run(argv[1]);return 0;}catch(const std::exception&e){std::cerr<<"NATIVE_FAIL "<<e.what()<<std::endl;return 1;}}
