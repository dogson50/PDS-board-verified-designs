    .section .text.start, "ax", @progbits
    .align 2
    .option norvc
    .globl _start
_start:
    la sp, __stack_top
    csrw mie, zero
    li t0, 8
    csrc mstatus, t0
    la t0, .Ltrap
    csrw mtvec, t0
    la t0, __bss_start
    la t1, __bss_end
.Lclear:
    bgeu t0, t1, .Lmain
    sw zero, 0(t0)
    addi t0, t0, 4
    j .Lclear
.Lmain:
    call main
.Lhalt:
    j .Lhalt
    .align 2
.Ltrap:
    /* Boot SRAM is reserved even while the application runs in DDR. */
    li sp, 0xff00
    call boot_trap
    j .Lhalt
