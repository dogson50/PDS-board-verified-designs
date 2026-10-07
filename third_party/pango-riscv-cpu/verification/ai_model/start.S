.section .text.init
.globl _start
.type _start, @function
_start:
    la sp, 0x00006000
    call main
1:
    j 1b
