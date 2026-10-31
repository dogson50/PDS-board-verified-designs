.section .text.entry,"ax",@progbits
.globl _start
_start:
    li sp, 0x84700000
    la t0, trap_entry
    csrw mtvec, t0
    call camera_cpu_main
1:  wfi
    j 1b
.align 2
trap_entry:
    li t0, 0x100030f0
    li t1, 0xbad0ca01
    sw t1, 0(t0)
2:  j 2b
