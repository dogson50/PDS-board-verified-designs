OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { BOOT (rwx) : ORIGIN = 0x2000, LENGTH = 0xdc00 }
SECTIONS {
    .text : ALIGN(4) { KEEP(*(.text.start)) *(.text .text.*) } > BOOT
    .rodata : ALIGN(4) { *(.rodata .rodata.*) } > BOOT
    .data : ALIGN(4) { *(.data .data.*) *(.sdata .sdata.*) } > BOOT
    .bss (NOLOAD) : ALIGN(4) { *(.bss .bss.*) *(.sbss .sbss.*) *(COMMON) } > BOOT
    ASSERT(SIZEOF(.data)==0,"loader must not require data relocation")
    ASSERT(. <= 0xfc00,"UART loader overlaps reserved stack")
    /DISCARD/ : { *(.comment) *(.eh_frame .eh_frame.*) *(.riscv.attributes) }
}
