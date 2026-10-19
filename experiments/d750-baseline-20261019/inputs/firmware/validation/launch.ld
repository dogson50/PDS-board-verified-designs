OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS { . = 0x2000; .text : { *(.text*) } .rodata : { *(.rodata*) } ASSERT(. < 0xee00, "SRAM wrapper overflow") }
