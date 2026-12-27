# mist_ep3_rules.S - atomics under contention, and the rules of the hart and of the SoC.
# Runs on 4 harts (tb_mist_ep3_smp4). tohost = 1 when all checks pass, else bit n+1 is set
# for each check n that failed.
#
# First all harts together: every hart adds to shared counters with every kind of atomic,
# back to back, so that one hart always starts an atomic when another one ends.
    .option norvc
    .equ N, 300
    .equ C, 0x80000300
.macro CHECK n, reg, val
    li   t5, \val
    beq  \reg, t5, 77f
    li   t5, 1 << (\n + 1)
    or   s11, s11, t5
77:
.endm
    .section .text.init, "ax"
    .globl _start
_start:
    .word 0x0000428B              # MHART x5
    li   s0, C
    li   s11, 0
    li   a1, 1
    li   a2, 256
    li   s2, N
    # 0: two fields of one word, two counters; a fourth of the additions with LR/SC and MADD
1:  amoadd.w x0, a1, (s0)
    amoadd.w x0, a2, (s0)
    amoadd.w a3, a1, (s0)
    addi s3, s0, 4
2:  lr.w a0, (s3)
    addi a0, a0, 1
    sc.w a4, a0, (s3)
    bnez a4, 2b
    .insn r 0x0B, 2, 0, a0, s3, a1        # MADD
    amoxor.w x0, a1, (s3)
    amoxor.w x0, a1, (s3)
    addi s2, s2, -1
    bnez s2, 1b
    # 1: swaps and stores of other bytes of the same word: nobody's byte may disappear
    add  s4, s0, x5
    addi s5, s0, 8
    li   s2, N
    li   a0, 0
3:  addi a0, a0, 1
    andi a0, a0, 0x7f
    sb   a0, 8(s4)
    amoor.w x0, x0, (s5)
    lbu  a3, 8(s4)
    beq  a3, a0, 4f
    addi s3, s0, 12
    amoadd.w x0, a1, (s3)                 # count the losses
4:  addi s2, s2, -1
    bnez s2, 3b
    # 6: a write of another hart to the mailbox ends a reservation there
    li   s6, 0x10000008
    addi s7, s0, 20                       # hand-over between hart 0 and hart 1
    li   a3, 1
    beq  x5, a3, 6f
    bnez x5, 8f
    lr.w a0, (s6)
    sw   a1, 0(s7)
5:  lw   a0, 0(s7)
    li   a3, 2
    bne  a0, a3, 5b
    sc.w a0, a1, (s6)
    CHECK 6, a0, 1
    lw   a0, 0(s6)
    CHECK 6, a0, 0x77
    j    8f
6:  lw   a0, 0(s7)
    beqz a0, 6b
    li   a0, 0x77
    sw   a0, 0(s6)
    li   a0, 2
    sw   a0, 0(s7)
8:
    # barrier
    addi s3, s0, 16
    amoadd.w x0, a1, (s3)
    bnez x5, park
5:  lw   a0, 16(s0)
    li   a3, 4
    bne  a0, a3, 5b
    lw   a0, 0(s0)
    CHECK 0, a0, 4 * N * (1 + 256 + 1)
    lw   a0, 4(s0)
    CHECK 0, a0, 4 * N * 2
    lw   a0, 12(s0)
    CHECK 1, a0, 0

    # From here on hart 0 alone.
.macro NOTHING n, code:vararg             # the instruction must leave a0 alone
    li   a0, 0x5A5A5A5A
    \code
    CHECK \n, a0, 0x5A5A5A5A
.endm
    # 2: FENCE ignores its register fields; encodings that do not exist write nothing
    li   s1, 0x80000400
    li   a5, 0x1234
    sw   a5, 0(s1)
    NOTHING 2, .word 0x0ff4850f                          # fence with rd = a0, rs1 = s1
    NOTHING 2, .word 0x0004a507                          # FLW opcode, rd = a0
    NOTHING 2, .insn r 0x33, 1, 0x20, a0, s1, s1
    NOTHING 2, .insn i 0x03, 3, a0, s1, 0
    NOTHING 2, .insn r 0x0B, 6, 0, a0, s1, s1
    NOTHING 2, .insn r 0x2F, 2, 0x14, a0, s1, s1         # atomic, funct5 = 00101
    NOTHING 2, .insn r 0x2F, 3, 0, a0, s1, s1            # amoadd.d
    lw   a3, 0(s1)
    CHECK 2, a3, 0x1234
    # 3: misaligned atomics have no effect
    addi s3, s1, 2
    NOTHING 3, amoadd.w a0, a5, (s3)
    NOTHING 3, lr.w a0, (s3)
    NOTHING 3, .insn r 0x0B, 1, 0, a0, s3, a5            # MSWAP
    lw   a3, 0(s1)
    CHECK 3, a3, 0x1234
    # 4: a custom atomic outside the shared memory reads zero, not another word
    li   s3, 0x90000400
    .insn r 0x0B, 1, 0, a0, s3, a5
    CHECK 4, a0, 0
    lw   a3, 0(s1)
    CHECK 4, a3, 0x1234
    # 5: a byte store to the mailbox changes one byte
    li   s3, 0x10000000
    li   a3, 0x11223344
    sw   a3, 8(s3)
    li   a4, 0x55
    sb   a4, 9(s3)
    lw   a0, 12(s3)
    CHECK 5, a0, 1
    lw   a0, 8(s3)
    CHECK 5, a0, 0x11225544
    lw   a0, 12(s3)
    CHECK 5, a0, 0

    li   t0, 0x20000000
    li   t1, 1
    beqz s11, 1f
    mv   t1, s11
1:  sw   t1, 0(t0)
2:  j    2b
park: j   park
