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
    addi sp, sp, -8
    sw t0, 0(sp)
    sw t1, 4(sp)
    csrr t0, mcause
    la t1, trap_cause
    sw t0, 0(t1)
    csrr t0, mtval
    la t1, trap_value
    sw t0, 0(t1)
    la t1, trap_count
    lw t0, 0(t1)
    addi t0, t0, 1
    sw t0, 0(t1)
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    lw t0, 0(sp)
    lw t1, 4(sp)
    addi sp, sp, 8
    mret
