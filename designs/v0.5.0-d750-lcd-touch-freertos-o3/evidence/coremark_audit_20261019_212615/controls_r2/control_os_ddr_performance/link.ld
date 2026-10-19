OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY {
    CODE (rx) : ORIGIN = 0x84000000, LENGTH = 0xe000
    DATA (rw) : ORIGIN = 0x84300000, LENGTH = 0x10000
}
SECTIONS {
    .text : ALIGN(4) { KEEP(*(.text.start)) *(.text .text.*) } > CODE
    .rodata : ALIGN(4) { *(.rodata .rodata.*) } > CODE
    .data : ALIGN(4) {
        __data_start = .; *(.sdata .sdata.*) *(.data .data.*)
        . = ALIGN(4); __data_end = .;
    } > DATA AT> CODE
    __data_load = LOADADDR(.data);
    .bss (NOLOAD) : ALIGN(4) {
        __bss_start = .; *(.sbss .sbss.*) *(.bss .bss.*) *(COMMON)
        . = ALIGN(4); __bss_end = .;
    } > DATA
    __stack_top = ORIGIN(DATA) + LENGTH(DATA);
    ASSERT(__bss_end <= __stack_top - 0x4000,"data overlaps stack")
    /DISCARD/ : { *(.comment) *(.eh_frame .eh_frame.*) *(.riscv.attributes) }
}
