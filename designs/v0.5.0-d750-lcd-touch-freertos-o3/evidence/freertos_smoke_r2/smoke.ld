OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { BOOT(rwx): ORIGIN = 0x2000,LENGTH = 0xe000 }
SECTIONS {
 .text : { KEEP(*(.text.start)) *(.text .text.*) } > BOOT
 .rodata : { *(.rodata .rodata.*) } > BOOT
 .data : { *(.sdata .sdata.*) *(.data .data.*) } > BOOT
 .bss (NOLOAD) : { . = ALIGN(16);__bss_start = .; *(.sbss .sbss.*) *(.bss .bss.*) *(COMMON) . = ALIGN(16); __bss_end = .; } > BOOT
 __ddr_bss_start = __bss_end; __ddr_bss_end = __bss_end; __stack_top = 0xfff0;
 ASSERT(__bss_end < 0xf000,"smoke exceeds SRAM")
 /DISCARD/ : { *(.comment) *(.eh_frame*) *(.riscv.attributes) }
}
