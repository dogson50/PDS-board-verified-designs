/* Read completed hardware post records before opening the atomic OSD stage.
 * The caller supplies MMIO, timer and reporting functions; no Golden is used. */
#ifndef NPU_TARGET_OSD_H
#define NPU_TARGET_OSD_H
#include <stdint.h>

static unsigned target_submit_osd(void) {
 uint32_t records[8][6];
 uint32_t count=osd_read(0x680),id=osd_read(0x0b8);
 uint32_t generation=osd_read(0x72c),begin;
 if((osd_read(0x600)&6u)!=2u||count>8||id==0)return 1;
#ifndef FULL74_ALLOW_EMPTY_OSD
 if(count==0)return 1;
#endif
 if(osd_read(0x700)!=0)return 2;
 for(unsigned i=0;i<count;++i) {
  osd_write(0x650,i);
  for(unsigned w=0;w<6;++w)records[i][w]=osd_read(0x684+w*4);
  if(records[i][0]>=records[i][2]||records[i][1]>=records[i][3]||
     records[i][2]>640||records[i][3]>640||
     (records[i][4]>>16)>=80||(records[i][4]&65535u)<26214)return 3;
  osd_record(i,records[i]);
 }
 osd_write(0x700,1);osd_write(0x704,id);osd_write(0x708,count);
 for(unsigned i=0;i<count;++i) {
  osd_write(0x70c,i);
  for(unsigned w=0;w<4;++w)osd_write(0x710+w*4,records[i][w]);
 }
 osd_fence();osd_write(0x700,2);begin=osd_ticks();
 for(;;) {
  uint32_t status=osd_read(0x700);
  if(status&4u)return 4;
  if(status==0&&osd_read(0x728)==id&&osd_read(0x72c)==generation+1u)break;
  if(osd_ticks()-begin>31250000u)return 5;
 }
 osd_committed(id,generation+1u,count);
 return 0;
}
#endif
