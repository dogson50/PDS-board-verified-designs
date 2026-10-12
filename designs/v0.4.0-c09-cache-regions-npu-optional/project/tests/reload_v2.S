.section .text.start
.globl _start
_start:
 li t0,0x4000
 li t2,0x10002000
1: lw t1,0(t0)
 xori t1,t1,546
 sw t1,0(t2)
 j 1b
