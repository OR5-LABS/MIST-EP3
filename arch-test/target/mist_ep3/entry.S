.section .text.trap, "ax", @progbits
.align 4
.globl _start
_start:
    /* Reset vector (RESET_PC) jumps to the test entry point */
    j rvtest_entry_point
