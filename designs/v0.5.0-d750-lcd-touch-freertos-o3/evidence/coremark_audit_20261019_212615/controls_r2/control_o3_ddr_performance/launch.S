.section .text.start,"ax",@progbits
.option norvc
.globl _start
_start:
    li sp, 0xff00
    csrw mie, zero
    li t0, 8
    csrc mstatus, t0
    la t0, trap
    csrw mtvec, t0
    la t0, image
    la t1, image_end
    li t2, 0x84000000
copy:
    bgeu t0, t1, copied
    lw t3, 0(t0)
    sw t3, 0(t2)
    addi t0, t0, 4
    addi t2, t2, 4
    j copy
copied:
    fence rw,rw
    fence.i
    li t0, 0x84000000
    jr t0
trap:
    li t0,0x10000000
wait:
    lw t1,4(t0)
    andi t1,t1,1
    bnez t1,wait
    li t1,33
    sw t1,0(t0)
    j wait
.section .rodata,"a",@progbits
.balign 4
image:
    .incbin "coremark.bin"
    .balign 4
image_end:
