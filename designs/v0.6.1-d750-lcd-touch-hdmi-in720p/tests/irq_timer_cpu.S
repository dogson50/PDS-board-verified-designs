.section .text.init
.global _start
_start:
    csrw mie,zero
    li sp,0xff00
    la t0,trap
    csrw mtvec,t0
    li s0,0                  /* touch IRQ entries */
    li s4,0                  /* timer IRQ entries */
    li s7,0                  /* UART IRQ entries */
    li s1,0x10006000
    li s2,0x10005000
    li s3,0x10002000
    li s5,0x10007000
    li t0,1
    sw t0,4(s3)
    /* Check the old LCD address still belongs to the D750 L2 endpoint. */
    li t0,0x10004000
    lw t1,12(t0)
    li t0,0x44324d31
    bne t0,t1,fail
    lw t1,16(s5)
    li t0,0x58544d31
    bne t0,t1,fail
    li t0,1
    sw t0,0x18(s1)
    lw t1,0x18(s1)
    bne t0,t1,fail
    li t0,0x5a
    sw t0,0(s1)
    lw t1,0(s1)
    bne t0,t1,fail
    li t0,1
    sw t0,0x14(s1)
    sw zero,0x30(s1)
    li t0,3
    sw t0,0x34(s1)          /* IRQ2 falling edge */
    li t0,-1
    sw t0,8(s5)
    lw t1,4(s5)
    sw t1,12(s5)
    lw t1,0(s5)
    addi t1,t1,2000
    sw t1,8(s5)
    fence iorw,iorw
    li t0,0x880
    csrw mie,t0
    csrsi mstatus,8
wait_done:
    li t0,2
    bne s0,t0,wait_done
    li t0,3
    bltu s4,t0,wait_done
    li t0,1
    bne s7,t0,wait_done
    csrw mie,zero
    li t0,-1
    sw t0,8(s5)
    sw t0,12(s5)
    lw t0,0(s2)
    bnez t0,fail
    li t0,0xa5
    sw t0,0(s3)
halt: j halt
.balign 256
trap:
    addi sp,sp,-16
    sw t0,0(sp)
    sw t1,4(sp)
    csrr t0,mcause
    li t1,0x80000007
    beq t0,t1,timer
    li t1,0x8000000b
    bne t0,t1,fail
    lw t0,0(s2)
    andi t1,t0,1
    bnez t1,uart
    andi t0,t0,4
    beqz t0,fail
    li t0,2
    sw t0,0x34(s1)          /* mask while claiming */
    li t0,4
    sw t0,0(s2)
    fence iorw,iorw
    li t0,1
    sw t0,4(s2)
    addi s0,s0,1
    li t0,3
    sw t0,0x34(s1)
    j trap_return
uart:
    li t0,0x10000008
    lw t1,0(t0)
    andi t1,t1,0xff
    li t0,0x63
    bne t0,t1,fail
    li t0,1
    sw t0,0(s2)
    fence iorw,iorw
    sw t0,4(s2)
    addi s7,s7,1
    j trap_return
timer:
    addi s4,s4,1
    li t0,-1
    sw t0,8(s5)
    lw t1,4(s5)
    sw t1,12(s5)
    lw t1,0(s5)
    addi t1,t1,2000
    sw t1,8(s5)
trap_return:
    fence iorw,iorw
    lw t0,0(sp)
    lw t1,4(sp)
    addi sp,sp,16
    mret
fail:
    csrw mie,zero
    li t0,0xee
    sw t0,0(s3)
    j fail
