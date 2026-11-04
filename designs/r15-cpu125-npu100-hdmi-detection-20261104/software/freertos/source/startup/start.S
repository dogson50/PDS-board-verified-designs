/* Minimal RV32IM reset entry for cpu_ddr_storage_subsystem. */
    .section .text.start, "ax", @progbits
    .align 2
    .globl _start
    .type _start, @function
    .option norvc

_start:
    /* CPU-owned DDR initial stack is separate from the cleared task arena. */
    la      sp, __stack_top

    /* Clear .bss before entering C.  No libc or runtime startup is required. */
    la      t0, __bss_start
    la      t1, __bss_end
.Lbss_clear:
    bgeu    t0, t1, .Lddr_init
    sw      zero, 0(t0)
    addi    t0, t0, 4
    j       .Lbss_clear

.Lddr_init:
    la      t0, __ddr_bss_start
    la      t1, __ddr_bss_end
.Lddr_clear:
    bgeu    t0, t1, .Lcall_main
    sw      zero, 0(t0)
    addi    t0, t0, 4
    j       .Lddr_clear

.Lcall_main:
    call    main

.Lhalt:
    /* A demo application should not return into unmapped memory. */
    j       .Lhalt

    .size _start, .-_start
