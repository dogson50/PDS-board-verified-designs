/*
 * Application executes in private cached DDR. The UART image has a separate
 * Boot SRAM entry at 0x2000 receives this image over UART, verifies CRC,
 * and executes fence.i before entering the application.
 * GUI buffers end at 0x84171000; task arena remains at 0x84200000.
 */
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    APP (rwx) : ORIGIN = 0x84300000, LENGTH = 0x00040000
    PRIVATE (rw) : ORIGIN = 0x84200000, LENGTH = 0x00010000
}

SECTIONS
{
    . = ORIGIN(APP);

    .text : ALIGN(4)
    {
        KEEP(*(.text.start))
        *(.text .text.*)
    } > APP

    .rodata : ALIGN(4)
    {
        *(.rodata .rodata.*)
    } > APP

    .data : ALIGN(4)
    {
        __data_start = .;
        *(.sdata .sdata.*)
        *(.data .data.*)
        __data_end = .;
    } > APP

    .bss (NOLOAD) : ALIGN(4)
    {
        __bss_start = .;
        *(.sbss .sbss.*)
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > APP

    . = ALIGN(16);
    __image_end = .;
    __stack_top = ORIGIN(PRIVATE) + LENGTH(PRIVATE);
    __stack_limit = __stack_top - 0x1000;

    ASSERT(__image_end <= ORIGIN(APP) + LENGTH(APP),
           "application exceeds reserved private DDR code region")

    /* CPU-owned cached DDR, disjoint from UI (ends at 0x84171000).
     * NOLOAD keeps initialized application bytes contiguous. */
    .ddr_bss (NOLOAD) : ALIGN(16)
    {
        __ddr_bss_start = .;
        *(.ddr_bss .ddr_bss.*)
        . = ALIGN(16);
        __ddr_bss_end = .;
    } > PRIVATE
    ASSERT(__ddr_bss_end <= __stack_limit,"private DDR workspace overlaps initial stack")

    /DISCARD/ :
    {
        *(.comment)
        *(.eh_frame .eh_frame.*)
        *(.riscv.attributes)
    }
}
