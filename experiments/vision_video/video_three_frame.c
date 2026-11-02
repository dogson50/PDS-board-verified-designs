/* Only snapshots and one read per stopped video bank; never writes DDR. */
#define main unused_snapshot_main
#include "video_diag_snapshot.c"
#undef main
#include "video_three_frame_core.h"

static unsigned argument(void) {
 for (unsigned wait = 0; wait < 20000000u; ++wait)
  if (REG(0x10000004u) & 2u) {
   unsigned c = REG(0x10000008u);
   if (c < '0' || c > '2') fail(10);
   return c - '0';
  }
 fail(11); return 0;
}
int main(void) {
 text("V3_BEGIN readonly_ddr=1\r\n");
 if (NPU(0) != 0x50313704u || NPU(0x810) != 0x090f1a0bu) fail(7);
 unsigned index = 0, scanned = 0;
 snapshot(index++);
 text("V3_READY commands_s_or_v_bank_phase\r\n");
 for (;;) if (REG(0x10000004u) & 2u) {
  unsigned c = REG(0x10000008u);
  if (c == 's') snapshot(index++);
  else if (c == 'v') {
   unsigned bank = argument(), phase = argument();
   if (scanned & (1u << bank)) fail(12);
   scanned |= 1u << bank;
   struct v3_result r = v3_scan((volatile const uint32_t *)
                              (0x80000000u + bank * 0x01000000u), phase);
   text("V3_DDR BANK="); hex(bank); text(" PHASE="); hex(phase);
   text(" MATCHES="); hex(r.matches); text(" FIRST_BAD="); hex(r.first_bad);
   text(" ACTUAL="); hex(r.actual); text(" EXPECTED="); hex(r.expected);
   text(" CRC="); hex(r.crc); text("\r\nV3_READ_END\r\n");
  } else fail(13);
 }
}
