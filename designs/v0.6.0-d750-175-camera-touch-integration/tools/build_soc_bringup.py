#!/usr/bin/env python3
"""Build a SRAM-resident board test without depending on an XBU1 boot ROM."""
from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
from pathlib import Path

START = r'''
.section .text.start,"ax",@progbits
.globl _start
_start:
 la sp, __stack_top
 csrw mie, zero
 li t0,8
 csrc mstatus,t0
 la t0,trap_entry
 csrw mtvec,t0
 la t0,__bss_start
 la t1,__bss_end
1: bgeu t0,t1,2f
 sw zero,0(t0)
 addi t0,t0,4
 j 1b
2: call main
3: j 3b
.balign 4
trap_entry:
 li sp,0xff00
 call board_trap
 j 3b
'''
LINK = r'''
ENTRY(_start)
MEMORY { SRAM (rwx) : ORIGIN = 0x2000, LENGTH = 0xd000 }
SECTIONS {
 .text : { *(.text.start) *(.text*) *(.rodata*) } > SRAM
 .data : { *(.sdata*) *(.data*) } > SRAM
 .bss (NOLOAD) : { . = ALIGN(4); __bss_start = .; *(.sbss*) *(.bss*) *(COMMON) . = ALIGN(4); __bss_end = .; } > SRAM
 __stack_top = 0xff00;
 ASSERT(__bss_end < 0xf000, "bringup firmware exceeds SRAM safety boundary")
}
'''
PREFIX = r'''
#include <stdint.h>
#define UART_TX (*(volatile uint32_t *)0x10000000u)
#define UART_STATUS (*(volatile uint32_t *)0x10000004u)
#define UART_RX (*(volatile uint32_t *)0x10000008u)
static void put(unsigned c) { while (!(UART_STATUS&1)) {} UART_TX=c; }
static void text(const char *s) { while (*s) put((unsigned char)*s++); }
static void hex(uint32_t n) { for (int s=28;s>=0;s-=4) put("0123456789abcdef"[(n>>s)&15]); }
static uint64_t cycles(void) {
 uint32_t hi,lo,again;
 do { __asm__ volatile("csrr %0,mcycleh":"=r"(hi));
      __asm__ volatile("csrr %0,mcycle":"=r"(lo));
      __asm__ volatile("csrr %0,mcycleh":"=r"(again)); } while (hi!=again);
 return ((uint64_t)hi<<32)|lo;
}
static void board_fail(uint32_t code) {
 *(volatile uint32_t *)0x9000f004u=code;
 *(volatile uint32_t *)0x9000f000u=0xbad00001u;
 text("SOC_BRINGUP_FAIL code=");hex(code);text("\r\n");for (;;) {}
}
void board_trap(void) {
 uint32_t cause,pc,value;
 __asm__ volatile("csrr %0,mcause":"=r"(cause));
 __asm__ volatile("csrr %0,mepc":"=r"(pc));
 __asm__ volatile("csrr %0,mtval":"=r"(value));
 text("SOC_BRINGUP_TRAP cause=");hex(cause);text(" pc=");hex(pc);text(" value=");hex(value);text("\r\n");for (;;) {}
}
'''
ARITHMETIC = r'''
static int golden_value(unsigned index) {
 unsigned channel=index%16;
 int input=(int)(uint8_t)(129u+37u*index);
 if(input>=128) input-=256;
 int product=input*(int)(channel+1);
 int divisor=1<<(channel%3+1);
 int scaled=product>=0?product/divisor:-((-product+divisor-1)/divisor);
 scaled+=(int)channel-4;
 if(scaled>127)scaled=127;
 if(scaled< -128)scaled=-128;
 return ((unsigned)scaled&255)^0x5a;
}
static void npu_arithmetic_golden(void) {
 volatile uint32_t *input=(volatile uint32_t *)0x90000108u;
 volatile uint32_t *output=(volatile uint32_t *)0x90002008u;
 wr(0x304,1);
 for(unsigned i=0;i<256;i++)wr(0x300,(i<<8)|(i^0x5a));
 for(unsigned c=0;c<16;c++) {
  wr(0x310,c);wr(0x314,c+1);
  wr(0x318,((uint32_t)(uint8_t)((int)c-4)<<5)|(c%3+1));
 }
 for(unsigned w=0;w<16;w++) {
  uint32_t packed=0;
  for(unsigned b=0;b<4;b++)packed|=(uint32_t)(uint8_t)(129u+37u*(w*4+b))<<(8*b);
  input[w]=packed;output[w]=0x55555555u;
 }
 wr(0x204,0x108);wr(0x208,0x2008);wr(0x20c,64);
 wr(0x214,16);wr(0x218,2);wr(0x200,1);
 unsigned limit=1000000;
 while(!(rd(0x200)&2))if(!--limit)board_fail(0x71000000u);
 if((rd(0x200)&0x1c)!=0)board_fail(0x71000001u);
 limit=100000;
 while(!(*(volatile uint32_t *)0x10005000u&2))
  if(!--limit)board_fail(0x71000002u);
 finish();
 *(volatile uint32_t *)0x10005000u=2;
 *(volatile uint32_t *)0x10005004u=1;
 for(unsigned w=0;w<16;w++) {
  uint32_t expected=0;
  for(unsigned b=0;b<4;b++)expected|=(uint32_t)golden_value(w*4+b)<<(8*b);
  if(output[w]!=expected)board_fail(0x72000000u|w);
 }
 text("NPU_ARITHMETIC_GOLDEN_PASS int8_mul_shift_saturate_lut=64 irq_pending=1\r\n");
}
'''

RAW_GEMM = r'''
static int matrix_a(unsigned k,unsigned r) { return (int)((k*7+r*3+1)%17)-8; }
static int matrix_b(unsigned k,unsigned c) { return (int)((k*5+c*11+2)%19)-9; }
static void raw_command(uint32_t w3,uint32_t w2,uint32_t w1,uint32_t w0) {
 wr(0x100,w0);wr(0x104,w1);wr(0x108,w2);wr(0x10c,w3);wr(0x110,1);
 uint32_t status=0;unsigned limit=100000;
 while(!(status&0x80000000u)) {
  status=rd(0x120);if(!--limit)board_fail(0x73000000u);
 }
 if((status&1023u)!=(0x35u<<2))board_fail(0x73010000u|(status&1023u));
}
static void npu_raw_gemm_golden(void) {
 volatile uint32_t *a=(volatile uint32_t *)0x90004000u;
 volatile uint32_t *b=(volatile uint32_t *)0x90005000u;
 volatile int32_t *c=(volatile int32_t *)0x90006000u;
 for(unsigned k=0;k<64;k++)for(unsigned w=0;w<4;w++) {
  uint32_t pa=0,pb=0;
  for(unsigned lane=0;lane<4;lane++) {
   pa|=(uint32_t)(uint8_t)matrix_a(k,w*4+lane)<<(lane*8);
   pb|=(uint32_t)(uint8_t)matrix_b(k,w*4+lane)<<(lane*8);
  }
  a[k*4+w]=pa;b[k*4+w]=pb;
 }
 for(unsigned i=0;i<256;i++)c[i]=0x55555555;
 __asm__ volatile("fence rw,rw" ::: "memory");
 uint32_t rb=rd(0x038),wb=rd(0x03c),begin=rd(0x00c);
 raw_command((2u<<28)|(0x35u<<20)|(1u<<11),0,0x4000,1024u<<16);
 raw_command((2u<<28)|(0x35u<<20)|(2u<<11),0,0x5000,1024u<<16);
 raw_command((1u<<28)|(0x35u<<20)|(1u<<17)|(2u<<14)|(3u<<11),
             (16u<<14)|(16u<<9)|64u,0,0);
 raw_command((4u<<28)|(0x35u<<20)|(3u<<17),0,0x6000,1024u<<16);
 uint32_t elapsed=rd(0x00c)-begin;
 if(rd(0x038)-rb!=2048||rd(0x03c)-wb!=1024)board_fail(0x73020000u);
 for(unsigned r=0;r<16;r++)for(unsigned col=0;col<16;col++) {
  int expected=0;
  for(unsigned k=0;k<64;k++)expected+=matrix_a(k,r)*matrix_b(k,col);
  if(c[r*16+col]!=expected)board_fail(0x74000000u|r*16+col);
 }
 text("NPU_RAW_GEMM_GOLDEN_PASS m=16 n=16 k=64 read_bytes=2048 write_bytes=1024 npu_cycles=");
 hex(elapsed);text("\r\n");
}
'''

SUFFIX = r'''
static void stress_window(uint32_t address) {
 volatile uint32_t *ddr=(volatile uint32_t *)(uintptr_t)address;
 for (unsigned pass=0;pass<2;pass++) {
  for (unsigned i=0;i<DDR_WORDS;i++) ddr[i]=(0x9e3779b9u*i)^0xa5c30000u^(0xffffffffu*pass);
  __asm__ volatile("fence rw,rw" ::: "memory");
  for (unsigned i=0;i<DDR_WORDS;i++)
   if(ddr[i]!=((0x9e3779b9u*i)^0xa5c30000u^(0xffffffffu*pass))) board_fail(0xdd000000u|i);
 }
}
int main(void) {
 text("SOC_BRINGUP_BEGIN CPU_PLL_TARGET_HZ=");hex(CPU_HZ);text(" NPU=1\r\n");
 stress_window(0x84400000u);
 text("DDR_CACHED_RW_PASS bytes=");hex(DDR_WORDS*4u);text(" patterns=2\r\n");
 /* Shared DDR bypasses both CPU caches; each access must reach the DMA/AXI path. */
 stress_window(0x90020000u);
 text("DDR_STRESS_PASS bytes=");hex(DDR_WORDS*4u);text(" patterns=2 uncached_address=90020000\r\n");
 npu_selftest();
 npu_arithmetic_golden();
 npu_raw_gemm_golden();
 DETAIL=0x00040003u;RESULT=0x600d600du;
 text("NPU_GOLDEN_PASS native_channels=1,8,16 concurrent_dma=1\r\nCLK_PROBE_READY\r\n");
 unsigned seq=0;
 for (;;) if (UART_STATUS&2) {
  unsigned command=UART_RX&255;
  if(command=='S') {
   uint64_t sample=cycles();
   text("CLK_SAMPLE sequence=");hex(++seq);text(" cycles=");
   hex((uint32_t)(sample>>32));hex((uint32_t)sample);text("\r\n");
  }
 }
}
'''


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--driver", type=Path, required=True, help="frozen cpu_npu_driver.c")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--toolchain", type=Path, required=True, help="directory containing riscv-none-elf-gcc")
    parser.add_argument("--cpu-hz", type=int, default=150000000)
    parser.add_argument("--ddr-words", type=int, default=262144)
    args = parser.parse_args()
    if not 0 < args.ddr_words <= 262144 or args.cpu_hz <= 0:
        parser.error("invalid CPU frequency or stress range")
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    driver = args.driver.read_text(encoding="utf-8")
    edits = {
        "int main(void)": "int npu_selftest(void)",
        "DETAIL=code; RESULT=0xbad00001u; for(;;){}": "DETAIL=code; RESULT=0xbad00001u; board_fail(code);",
        "DETAIL=0x00040003u;RESULT=0x600d600du;\n for(;;){}": "return 0;",
        "0x84060000u": "0x84500000u",
    }
    for old, new in edits.items():
        if driver.count(old) != 1:
            raise ValueError(f"unexpected frozen driver, cannot safely replace {old!r}")
        driver = driver.replace(old, new)
    for name, data in {"start.S": START, "link.ld": LINK, "bringup.c": PREFIX + driver + ARITHMETIC + RAW_GEMM + SUFFIX}.items():
        (out / name).write_text(data, encoding="ascii")
    extension = ".exe" if (args.toolchain / "riscv-none-elf-gcc.exe").exists() else ""
    gcc = args.toolchain / ("riscv-none-elf-gcc" + extension)
    command = [str(gcc), "-march=rv32im_zicsr_zifencei", "-mabi=ilp32", "-O3", "-mno-relax",
               "-msmall-data-limit=0", "-ffreestanding", "-fno-builtin", "-nostdlib",
               f"-DCPU_HZ={args.cpu_hz}u", f"-DDDR_WORDS={args.ddr_words}u", "-T", str(out / "link.ld"),
               str(out / "start.S"), str(out / "bringup.c"), "-lgcc", "-o", str(out / "bringup.elf")]
    compiled = subprocess.run(command, capture_output=True, text=True, timeout=120)
    (out / "compile.log").write_text(compiled.stdout + compiled.stderr, encoding="utf-8")
    compiled.check_returncode()
    subprocess.run([str(args.toolchain / ("riscv-none-elf-objcopy" + extension)), "-O", "binary",
                    str(out / "bringup.elf"), str(out / "bringup.bin")], check=True, timeout=30)
    blob = (out / "bringup.bin").read_bytes()
    padded = blob + bytes((-len(blob)) % 4)
    memh = "@00000800\n" + "".join(f"{int.from_bytes(padded[i:i+4], 'little'):08x}\n" for i in range(0, len(padded), 4))
    (out / "bringup.memh").write_text(memh, encoding="ascii")
    report = {"status": "BUILD_PASS_NOT_BOARD_TESTED", "cpu_nominal_hz": args.cpu_hz,
              "ddr_stress_bytes": args.ddr_words * 4,
              "npu_test": "native layout + concurrent DMA + signed INT8 multiply/shift/saturate/LUT + IRQ pending + raw scratchpad16x16x64 GEMM Golden",
              "memory": {"video_local": "0x00000000..0x03ffffff", "npu_local": "0x10000000..0x10020fff",
                         "stress_cpu": "0x84400000", "stress_uncached_cpu": "0x90020000",
                         "private_cpu": "0x84500000"},
              "load_address": "0x2000", "protocol": "hardware SRAM loader; no XBU1 dependency",
              "driver_sha256": hashlib.sha256(args.driver.read_bytes()).hexdigest(), "command": command,
              "files": {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in out.iterdir() if p.is_file()}}
    (out / "BUILD_RESULT.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
