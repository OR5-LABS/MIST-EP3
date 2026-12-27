# mist_ep3_fault.S - every kind of fault, in the order of programs/mist_ep3_fault.expected. Hart h runs
# only the first h + 1 of them, so that the reports of different harts can be told apart.
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    .word 0x0000428B              # MHART x5
    li   s1, 0x80000402
    csrr a0, mstatus              # not implemented
    beqz x5, all
    .word 0xffffffff
    li   a1, 1
    beq  x5, a1, end
    ecall
    j    end
all: amoadd.w a0, a0, (s1)        # misaligned
    lr.w a0, (s1)
    .insn r 0x0B, 3, 0, a0, s1, x0 # MLR, misaligned
    fence
    wfi
    .half 0x0000, 0x0001          # illegal compressed instruction, then c.nop
    ebreak
    li   a0, 400
1:  addi a0, a0, -1
    bnez a0, 1b
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)
end: j   end
