ENTRY(_start)
SECTIONS {
  . = 0x2000;
  .text : { *(.text.start) *(.text*) }
  .rodata : { *(.rodata*) }
  .data : { *(.data*) }
  .bss : { *(.bss*) *(COMMON) }
  ASSERT(. < 0xe000, "Boot test image overlaps stack")
}
