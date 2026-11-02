/* Fresh FPGA configuration, one stopped-input readback only. No cache alias. */
#define main unused_snapshot_main
#include "video_diag_snapshot.c"
#undef main
static void readback(void) {
 static const uint32_t colors[8]={0,0x00ffffff,0x00ff0000,0x0000ff00,
                                 0x000000ff,0x00ffff00,0x0000ffff,0x00ff00ff};
 text("VDG_DDR_BEGIN cold_first_read_only=1\r\n");
 for(unsigned bank=0;bank<3;bank++) {
  volatile const uint32_t *p=(volatile const uint32_t *)(0x80000000u+bank*0x01000000u);
  uint32_t matches=0,first=921600,actual=0,expected=0,crc=0xffffffffu;
  for(unsigned i=0;i<921600;i++) {
   uint32_t value=p[i],want=colors[(i%1280)/160];
   if(value==want)matches++;
   else if(first==921600u){first=i;actual=value;expected=want;}
   for(unsigned b=0;b<4;b++) {
    crc^=(value>>(8*b))&255u;
    for(unsigned bit=0;bit<8;bit++)crc=(crc>>1)^(0xedb88320u&-(crc&1u));
   }
  }
  text("VDG_DDR BANK=");hex(bank);text(" MATCHES=");hex(matches);
  text(" FIRST_BAD=");hex(first);text(" ACTUAL=");hex(actual);
  text(" EXPECTED=");hex(expected);text(" CRC=");hex(~crc);text("\r\n");
 }
 text("VDG_DDR_END\r\n");
}
int main(void) {
 text("RC2_VIDEO_DIAG_BEGIN cold_ddr_not_read=1\r\n");
 if(NPU(0)!=0x50313704u || NPU(0x810)!=0x090f1a0bu)fail(7);
 snapshot(0);text("VDG_READY send_s_or_once_d\r\n");
 unsigned index=1,read_once=0;
 for(;;)if(REG(0x10000004u)&2u) {
  unsigned c=REG(0x10000008u);
  if(c=='s')snapshot(index++);
  if(c=='d') {
   if(read_once)fail(9);
   read_once=1;readback();snapshot(index++);
  }
 }
}
