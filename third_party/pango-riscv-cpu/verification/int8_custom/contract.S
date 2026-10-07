.section .text.init
.globl _start
_start:
    li sp, 0xfff0
    la t0, handler
    csrw mtvec, t0
    li s0, 0
    li s1, 0
    li a0, 0x80808080
    li a1, 0x80808080
    la s2, test_dot
test_dot:
    .insn r 0x0b, 0, 0, a2, a0, a1
#if EXPECT_CUSTOM_DOT4
    addi a3, a2, 1
    li t0, 65537
    bne a3, t0, fail
    bnez s0, fail
    .insn r 0x0b, 0, 0, a2, a2, zero
    bnez a2, fail
    .insn r 0x0b, 0, 0, zero, a0, a1
    bnez zero, fail
#else
    li t0, 1
    bne s0, t0, fail
#endif
    la s2, reserved
reserved:
    .word 0x0200000b
    li t6, 123
    beq zero, zero, skipped
    .insn r 0x0b, 0, 0, t6, a0, a1
    .word 0xffffffff
skipped:
    li t0, 123
    bne t6, t0, fail
#if EXPECT_CUSTOM_DOT4
    li t0, 1
#else
    li t0, 2
#endif
    bne s0, t0, fail
    la t1, pass_text
print_pass:
    lbu t0, 0(t1)
    beqz t0, pass_exit
    li t2, 0x01000000
    or t0, t0, t2
    csrw dscratch, t0
    addi t1, t1, 1
    j print_pass
pass_exit:
    li t0, 0x04000000
    csrw dscratch, t0
    csrw dscratch, zero
1:  j 1b
handler:
    csrr t0, mcause
    li t1, 2
    bne t0, t1, fail
    csrr t0, mepc
    bne t0, s2, fail
    lw t1, 0(t0)
    csrr t2, mtval
    bne t1, t2, fail
    addi t0, t0, 4
    csrw mepc, t0
    addi s0, s0, 1
    mret
fail:
    li t0, 1
    csrw dscratch, t0
2:  j 2b
.section .rodata
pass_text: .asciz "DOT4_CONTRACT_PASS\n"
