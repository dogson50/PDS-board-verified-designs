/* Read the stopped sender's retained buffers; never write video memory. */
#define main unused_osd_main
#include "hdmi_osd_diagnostic.c"
#undef main
int main(void) {
 static const uint32_t colors[8]={0,0x00ffffff,0x00ff0000,0x0000ff00,
                                0x000000ff,0x00ffff00,0x0000ffff,0x00ff00ff};
 text("RC2_VIDEO_BOUNDARY_BEGIN\r\n");
 if(NPU(0)!=0x50313704u || NPU(0x004)!=0 || NPU(0x0b0)!=1u)fail(6);
 for(unsigned bank=0;bank<3;bank++) {
  volatile const uint32_t *pixels=(volatile const uint32_t *)(0x80000000u+bank*0x01000000u);
  uint32_t matches=0,first=921600,observed=0,wanted=0,last=0,high=0,rows=0;
  for(unsigned y=0;y<720;y++) {
   unsigned row_matches=0;
   for(unsigned x=0;x<1280;x++) {
    uint32_t i=y*1280u+x,value=pixels[i],expected=colors[x/160u];
    if(value==expected) { matches++;row_matches++;last=i; }
    else if(first==921600u) { first=i;observed=value;wanted=expected; }
    if(value&0xff000000u)high++;
   }
   if(row_matches==1280u)rows++;
  }
  text("BANK=");hex(bank);text(" MATCHES=");hex(matches);
  text(" FIRST_BAD=");hex(first);text(" ACTUAL=");hex(observed);text(" EXPECTED=");hex(wanted);
  text(" LAST_MATCH=");hex(last);text(" HIGH_BYTE_NONZERO=");hex(high);
  text(" COMPLETE_ROWS=");hex(rows);text("\r\n");
 }
 text("RC2_VIDEO_BOUNDARY_DONE banks=00000003 pixels=002a3000\r\n");
 for(;;) {}
}
