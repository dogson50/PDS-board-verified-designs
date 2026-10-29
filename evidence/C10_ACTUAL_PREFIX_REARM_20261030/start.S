.section .text.start
.globl _start
_start:
  li sp,0x84210000
  la t0,trap
  csrw mtvec,t0
  csrw mie,zero
  call main
1: j 1b
.balign 4
trap:
  li t0,0x10002000
  li t1,0xbad000f0
  sw t1,0(t0)
2: j 2b
