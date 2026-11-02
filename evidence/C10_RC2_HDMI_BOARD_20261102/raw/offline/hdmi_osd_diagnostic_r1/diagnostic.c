#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(a))
#define NPU(a) REG(0x10003000u + (a))
static void put(unsigned c) { while (!(REG(0x10000004u) & 1)) {} REG(0x10000000u)=c; }
static void text(const char *s) { while (*s) put((unsigned char)*s++); }
static void hex(uint32_t n) { for (int s=28;s>=0;s-=4) put("0123456789abcdef"[(n>>s)&15]); }
static void fail(uint32_t code) { text("RC2_HDMI_OSD_FAIL code=");hex(code);text("\r\n");for (;;) {} }
void board_trap(void) {
 uint32_t cause,pc;
 __asm__ volatile("csrr %0,mcause":"=r"(cause));
 __asm__ volatile("csrr %0,mepc":"=r"(pc));
 text("RC2_HDMI_OSD_TRAP cause=");hex(cause);text(" pc=");hex(pc);text("\r\n");for (;;) {}
}
int main(void) {
 text("RC2_HDMI_OSD_BEGIN\r\n");
 uint32_t id=NPU(0),generation=NPU(0x72c);
 text("RC2_HDMI_OSD_ENDPOINT=");hex(id);text("\r\n");
 if(id!=0x50313704u)fail(1);
 if(NPU(0x700)&5u)fail(2);
 NPU(0x700)=1;NPU(0x704)=0x48444d31u;NPU(0x708)=8;
 for(unsigned i=0;i<8;i++) {
  NPU(0x70c)=i;NPU(0x710)=40+i;NPU(0x714)=180+i;
  NPU(0x718)=600-i;NPU(0x71c)=460-i;
 }
 __asm__ volatile("fence iorw,iorw":::"memory");
 NPU(0x700)=2;
 uint32_t start,now;
 __asm__ volatile("csrr %0,mcycle":"=r"(start));
 while(NPU(0x728)!=0x48444d31u||NPU(0x72c)!=generation+1u) {
  if(NPU(0x700)&4u)fail(3);
  __asm__ volatile("csrr %0,mcycle":"=r"(now));
  if((uint32_t)(now-start)>31250000u)fail(4);
 }
 uint32_t status=NPU(0x700);
 if(status!=0)fail(5);
 text("RC2_HDMI_OSD_COMMITTED id=");hex(NPU(0x728));
 text(" gen=");hex(NPU(0x72c));text(" stat=");hex(status);
 text(" video=");hex(NPU(0x0b0));text("\r\n");
 text("RC2_HDMI_OSD_EXPECT_GREEN_FRAME\r\n");
 for (;;) {}
}
