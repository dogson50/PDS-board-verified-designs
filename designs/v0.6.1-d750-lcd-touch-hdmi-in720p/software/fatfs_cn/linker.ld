/*
 * Linker layout for the current SoC Boot SRAM.
 *
 * CPU reset_vector_i = 0x00002000, so the first instruction must be linked
 * at that byte address.  Boot SRAM ends at 0x00010000; the final 4 KiB is
 * reserved for the initial stack.
 */
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    BOOT (rwx) : ORIGIN = 0x00002000, LENGTH = 0x0000E000
}

SECTIONS
{
    . = ORIGIN(BOOT);

    .text : ALIGN(4)
    {
        KEEP(*(.text.start))
        *(.text .text.*)
    } > BOOT

    .rodata : ALIGN(4)
    {
        *(.rodata .rodata.*)
    } > BOOT

    .data : ALIGN(4)
    {
        __data_start = .;
        *(.sdata .sdata.*)
        *(.data .data.*)
        __data_end = .;
    } > BOOT

    .bss (NOLOAD) : ALIGN(4)
    {
        __bss_start = .;
        *(.sbss .sbss.*)
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > BOOT

    . = ALIGN(16);
    __image_end = .;
    __stack_top = ORIGIN(BOOT) + LENGTH(BOOT);
    __stack_limit = __stack_top - 0x1000;

    ASSERT(__image_end <= __stack_limit,
           "firmware image overlaps the reserved 4 KiB stack")

    /DISCARD/ :
    {
        *(.comment)
        *(.eh_frame .eh_frame.*)
        *(.riscv.attributes)
    }
}
