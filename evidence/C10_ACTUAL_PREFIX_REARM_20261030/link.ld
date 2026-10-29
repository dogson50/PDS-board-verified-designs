ENTRY(_start)
SECTIONS { . = 0x84300000; .text : { *(.text.start) *(.text*) } .rodata : { *(.rodata*) } .data : { *(.data*) } .bss : { *(.bss*) *(COMMON) } ASSERT(. < 0x84340000,"application overflow") }
