OUTPUT_ARCH("riscv")
ENTRY(_start)

SECTIONS
{
  . = 0x00002000;
  .text.init : { KEEP(*(.text.init)) }
  .text      : { *(.text .text.*) }
  .rodata    : { *(.rodata .rodata.*) }
  .data      : { *(.data .data.*) }
  .bss (NOLOAD) : { *(.bss .bss.* COMMON) }

  .stack 0x00005000 :
  {
    . += 0x1000;
  }

  . = ALIGN(4);
  _end = .;
}
