
ENTRY(_start)
MEMORY { SRAM (rwx) : ORIGIN = 0x2000, LENGTH = 0xd000 }
SECTIONS {
 .text : { *(.text.start) *(.text*) *(.rodata*) } > SRAM
 .data : { *(.sdata*) *(.data*) } > SRAM
 .bss (NOLOAD) : { . = ALIGN(4); __bss_start = .; *(.sbss*) *(.bss*) *(COMMON) . = ALIGN(4); __bss_end = .; } > SRAM
 __stack_top = 0xff00;
 ASSERT(__bss_end < 0xf000, "bringup firmware exceeds SRAM safety boundary")
}
