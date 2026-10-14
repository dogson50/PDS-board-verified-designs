OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { DDR (rwx) : ORIGIN = 0x84000000, LENGTH = 0x01000000 }
SECTIONS {
    . = ORIGIN(DDR);
    .text : ALIGN(4) { KEEP(*(.text.start)) *(.text .text.*) } > DDR
    .rodata : ALIGN(4) { *(.rodata .rodata.*) } > DDR
    .data : ALIGN(4) { *(.sdata .sdata.*) *(.data .data.*) } > DDR
    .bss (NOLOAD) : ALIGN(4) {
        __bss_start = .; *(.sbss .sbss.*) *(.bss .bss.*) *(COMMON)
        . = ALIGN(4); __bss_end = .;
    } > DDR
    __stack_top = ORIGIN(DDR) + LENGTH(DDR);
    ASSERT(__bss_end <= __stack_top - 0x4000, "application overlaps stack")
    /DISCARD/ : { *(.comment) *(.eh_frame .eh_frame.*) *(.riscv.attributes) }
}
