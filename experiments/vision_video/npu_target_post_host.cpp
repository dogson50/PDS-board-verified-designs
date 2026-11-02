// Post-only RTL harness: head tensors are independent-oracle inputs, not NPU outputs.
#include "Vnpu_yolo_post_candidate.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <stdexcept>
#include <string>
#include <vector>
#include "target_post_config.h"

static void check(bool ok,const char *why){if(!ok)throw std::runtime_error(why);}
struct Bench {
 Vnpu_yolo_post_candidate d;
 std::vector<std::vector<uint8_t>> data;
 std::vector<uint8_t> response;
 unsigned offset=0,cycles=0,commands=0,beats=0;
 void tick(){
  check(++cycles<2000000,"post watchdog");
  d.clk=0;d.rd_cmd_ready_i=response.empty()&&(cycles%5!=0);
  d.rd_valid_i=!response.empty()&&(cycles%7!=0);d.rd_keep_i=255;
  d.rd_last_i=d.rd_valid_i&&offset+8==response.size();d.rd_error_i=0;d.rd_data_i=0;
  if(d.rd_valid_i)for(unsigned i=0;i<8;++i)d.rd_data_i|=uint64_t(response.at(offset+i))<<(8*i);
  d.eval();
  bool command=d.rd_cmd_valid_o&&d.rd_cmd_ready_i,take=d.rd_valid_i&&d.rd_ready_o;
  unsigned address=d.rd_addr_o,bytes=d.rd_bytes_o;
  d.clk=1;d.eval();
  if(take){++beats;offset+=8;if(offset==response.size()){response.clear();offset=0;}}
  if(command){
   check(response.empty()&&bytes==256,"bad post DMA shape");
   bool found=false;
   for(unsigned i=0;i<6;++i)if(address>=head_base[i]&&uint64_t(address)+bytes<=uint64_t(head_base[i])+data[i].size()){
    check(!found,"overlapping head region");found=true;
    unsigned begin=address-head_base[i];response.assign(data[i].begin()+begin,data[i].begin()+begin+bytes);
   }
   check(found,"post read outside six computed head tensors");++commands;
  }
 }
 void write(unsigned a,unsigned value){d.cfg_wr_i=1;d.cfg_addr_i=a;d.cfg_data_i=value;tick();d.cfg_wr_i=0;tick();}
 uint32_t read(unsigned a){d.cfg_rd_addr_i=a;tick();tick();d.eval();return d.cfg_rd_data_o;}
};
int main(int argc,char **argv){
 try{
  Verilated::commandArgs(argc,argv);check(argc==3,"input root and actual record path required");
  Bench b;b.d.rst_n=0;b.d.head_ready_i=7;b.d.done_ready_i=0;b.d.cmd_valid_i=0;b.d.cfg_wr_i=0;
  for(unsigned i=0;i<6;++i){
   std::ifstream input(std::string(argv[1])+"/op"+std::to_string(head_op[i])+"_act.bin",std::ios::binary);
   check(bool(input),"head input missing");b.data.emplace_back(std::istreambuf_iterator<char>(input),std::istreambuf_iterator<char>());
  }
  for(unsigned i=0;i<5;++i)b.tick();b.d.rst_n=1;b.tick();
  for(const auto &row:post_config)b.write(row[0],row[1]);
  check(b.d.cmd_ready_o,"post not idle");b.d.cmd_valid_i=1;b.tick();b.d.cmd_valid_i=0;
  while(!b.d.done_valid_o)b.tick();
  check((b.read(0x600)&6u)==2u,"post error");
  for(const auto &row:post_expected){
   uint32_t actual=b.read(row[0]);
   if(actual!=row[1]){std::fprintf(stderr,"POST register=%03x got=%08x expected=%08x\n",row[0],actual,row[1]);throw std::runtime_error("post aggregate mismatch");}
  }
  std::ofstream output(argv[2]);
  for(unsigned i=0;i<sizeof(detection)/sizeof(detection[0]);++i){
   b.write(0x650,i);
   for(unsigned w=0;w<6;++w){uint32_t actual=b.read(0x684+w*4);check(actual==detection[i][w],"post detection field mismatch");char word[16];std::snprintf(word,sizeof(word),"%08x\n",actual);output<<word;}
  }
  check(bool(output),"actual post records write failed");
  std::printf("PASS_TARGET_POST_RTL positions=8400 kept=%zu commands=%u beats=%u cycles=%u all_fields_exact=1\n",
      sizeof(detection)/sizeof(detection[0]),b.commands,b.beats,b.cycles);
 }catch(const std::exception &e){std::fprintf(stderr,"FAIL_TARGET_POST %s\n",e.what());return 1;}
}
