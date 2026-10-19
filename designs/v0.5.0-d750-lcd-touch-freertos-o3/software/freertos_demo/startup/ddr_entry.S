.section .text.start,"ax",@progbits
.option norvc
.globl _start
_start:
    csrw mie,zero
    li t0,8
    csrc mstatus,t0
    li sp,0xff00
    la t0,.Ltrap
    csrw mtvec,t0
    call ddr_loader_main
.Lhalt:
    j .Lhalt
.balign 4
.Ltrap:
    li sp,0xff00
    call ddr_loader_trap
    j .Lhalt
