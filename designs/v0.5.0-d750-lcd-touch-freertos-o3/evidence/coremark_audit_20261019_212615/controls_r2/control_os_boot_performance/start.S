.section .text.start,"ax",@progbits
.option norvc
.globl _start
_start:
    la sp,__stack_top
    csrw mie,zero
    li t0,8
    csrc mstatus,t0
    la t0,.Ltrap
    csrw mtvec,t0
    la t0,__data_load
    la t1,__data_start
    la t2,__data_end
.Ldata:
    bgeu t1,t2,.Lbss_init
    lw t3,0(t0)
    sw t3,0(t1)
    addi t0,t0,4
    addi t1,t1,4
    j .Ldata
.Lbss_init:
    la t0,__bss_start
    la t1,__bss_end
.Lbss:
    bgeu t0,t1,.Lmain
    sw zero,0(t0)
    addi t0,t0,4
    j .Lbss
.Lmain:
    call main
.Lhalt:
    j .Lhalt
.Ltrap:
    li sp,0xff00
    call boot_trap
    j .Lhalt
