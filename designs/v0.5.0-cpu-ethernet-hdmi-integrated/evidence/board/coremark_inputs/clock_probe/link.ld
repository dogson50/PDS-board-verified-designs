/*
 * Linker layout for the standalone CoreMark image.
 *
 * The UART loader writes the image into the 64 KiB Boot SRAM.  The CPU
 * reset vector is 0x00002000, so the first loadable byte must be there.  The
 * final 4 KiB is reserved for the initial stack; the ASSERT keeps a larger
 * CoreMark configuration from silently overwriting it.
 */
OUTPUT_ARCH("riscv")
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
         "CoreMark image overlaps the reserved 4 KiB stack")

  /DISCARD/ :
  {
    *(.comment)
    *(.eh_frame .eh_frame.*)
    *(.riscv.attributes)
  }
}
