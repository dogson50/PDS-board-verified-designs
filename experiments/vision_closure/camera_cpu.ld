OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS {
  . = 0x84300000;
  .text : { KEEP(*(.text.entry)) *(.text*) }
  .rodata : { *(.rodata*) }
  .data : { *(.data*) }
  .bss : { *(.bss*) *(COMMON) }
  ASSERT(. < 0x84310000, "isolated pixel test exceeds64KiB")
}
