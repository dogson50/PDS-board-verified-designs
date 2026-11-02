/* Reuse only SRAM/UART/trap helpers. The OSD main is not called. */
#define main unused_osd_main
#include "hdmi_osd_diagnostic.c"
#undef main
int main(void) {
 static const uint32_t expected[8]={0x00000000,0x00ffffff,0x00ff0000,0x0000ff00,
                                  0x000000ff,0x00ffff00,0x0000ffff,0x00ff00ff};
 static const unsigned rows[3]={0,359,719};
 unsigned matches=0;
 text("RC2_VIDEO_DDR_SNAPSHOT_BEGIN\r\n");
 text("OSD_ID=");hex(NPU(0x728));text(" OSD_GEN=");hex(NPU(0x72c));text("\r\n");
 for(unsigned buffer=0;buffer<3;buffer++)for(unsigned row=0;row<3;row++) {
  uint32_t base=0x80000000u+buffer*0x01000000u;
  text("BUF=");hex(buffer);text(" ROW=");hex(rows[row]);text(" RGB=");
  for(unsigned bar=0;bar<8;bar++) {
   volatile const uint32_t *pixel=(volatile const uint32_t *)(base+4u*(rows[row]*1280u+bar*160u+80u));
   uint32_t value=*pixel;
   if(value==expected[bar])matches++;
   hex(value);put(' ');
  }
  text("\r\n");
 }
 text("RC2_VIDEO_DDR_SNAPSHOT_DONE total=00000048 matches=");hex(matches);text("\r\n");
 for (;;) {}
}
