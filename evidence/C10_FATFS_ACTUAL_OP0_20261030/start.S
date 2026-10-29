.section .text.start
.globl _start
_start:
  li sp,0x84210000
  la t0,trap
  csrw mtvec,t0
  csrw mie,zero
  la t0,__bss_start
  la t1,__bss_end
1:
  bgeu t0,t1,2f
  sw zero,0(t0)
  addi t0,t0,4
  j 1b
2:
  call main
3: j 3b
.balign 4
trap:
  li t0,0x10002000
  li t1,0xbad052f0
  sw t1,0(t0)
  csrr t1,mcause
  sw t1,0(t0)
  csrr t1,mepc
  sw t1,0(t0)
4: j 4b
