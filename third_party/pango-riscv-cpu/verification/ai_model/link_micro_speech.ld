OUTPUT_ARCH("riscv")
ENTRY(_start)
SECTIONS
{
  . = 0x2000;
  .text : { KEEP(*(.text.init)) *(.text .text.*) }
  .rodata : { *(.rodata .rodata.* .srodata .srodata.*) }
  .data : { *(.data .data.* .sdata .sdata.*) }
  .bss (NOLOAD) : { *(.bss .bss.* .sbss .sbss.* COMMON) }
  _end = .;
  ASSERT(_end <= 0xe000, "Official micro_speech overlaps reserved 8 KiB stack")
  .stack 0xe000 (NOLOAD) : { . += 0x2000; }
}
