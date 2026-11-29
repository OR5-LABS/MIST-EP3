// programs/mist_ep3_cov.S — coverage closure stimulus for MIST-EP2
.section .text.init, "ax"
.globl _start

_start:
    li   sp, 0x80008000

    // 1. Trap setup
    la   t0, trap_handler
    csrw mtvec, t0

    // 2. CSR coverage
    li   t1, 0x12345678
    csrw mcause, t1
    csrw mtval, t1
    csrw mscratch, t1
    csrw mepc, t1

    csrwi mscratch, 0x1F
    csrsi mscratch, 0x05
    csrci mscratch, 0x02

    // 3. Multiplier / Divider full operations
    li   t0, 0x80000000
    li   t1, -1
    div  t2, t0, t1         // overflow
    rem  t2, t0, t1
    div  t2, t0, x0         // div by zero
    divu t2, t0, x0
    rem  t2, t0, x0
    remu t2, t0, x0
    mulh t2, t0, t1
    mulhsu t2, t0, t1
    mulhu t2, t0, t1

    // Normal multi-cycle divisions
    li   a0, 1000
    li   a1, 7
    div  a2, a0, a1
    rem  a3, a0, a1
    divu a4, a0, a1
    remu a5, a0, a1
    li   a0, -1000
    div  a2, a0, a1
    rem  a3, a0, a1

    // 4. DRAM byte/halfword memory transactions
    li   t2, 0x80001000
    li   t3, 0xA5C3F012
    sw   t3, 0(t2)
    sb   t3, 4(t2)
    sh   t3, 6(t2)
    lb   t4, 4(t2)
    lbu  t4, 4(t2)
    lh   t4, 6(t2)
    lhu  t4, 6(t2)

    // 5. AMO operations
    li   t2, 0x80002000
    li   t3, 10
    sw   t3, 0(t2)
    lr.w t4, (t2)
    sc.w t5, t3, (t2)
    amoswap.w t4, t3, (t2)
    amoadd.w  t4, t3, (t2)
    amoand.w  t4, t3, (t2)
    amoor.w   t4, t3, (t2)
    amoxor.w  t4, t3, (t2)
    amomin.w  t4, t3, (t2)
    amomax.w  t4, t3, (t2)
    amominu.w t4, t3, (t2)
    amomaxu.w t4, t3, (t2)

    // 6. JALR and FENCE
    la   t0, 1f
    jalr t1, t0, 0
1:
    fence
    fence.i

    // 7. SIMT instructions with various masks
    li   a5, 0x55
    .insn r 0x0B, 0, 0x00, x0, a5, x0      // VSETMASK 0x55
    li   a0, 0x42
    .insn r 0x0B, 0, 0x01, x2, a0, x0      // VBCAST 0x42 to vreg2
    .insn r 0x0B, 0, 0x20, x3, x2, x0      // VREDSUM vreg2

    li   a5, 0xAA
    .insn r 0x0B, 0, 0x00, x0, a5, x0      // VSETMASK 0xAA
    .insn r 0x0B, 0, 0x10, x4, x2, x2      // VADD vreg4 = vreg2 + vreg2
    .insn r 0x0B, 0, 0x30, x5, x4, x0      // VLT

    li   a5, 0x00
    .insn r 0x0B, 0, 0x00, x0, a5, x0      // VSETMASK 0x00 (empty warp)
    .insn r 0x0B, 0, 0x20, x6, x4, x0      // VREDSUM with 0 active

    // 8. Compressed instructions and straddle fetch
    c.nop
    addi s1, x0, 100                       // 32-bit op at 2-byte aligned PC (triggers S_FETCH2)
    c.li s2, 5
    c.addi s2, 1
    c.mv s3, s2

    // 9. Traps: Illegal instructions
    la   s0, resume_1
    .word 0x00004073        // SYSTEM invalid funct3

resume_1:
    la   s0, resume_2
    .word 0x04005013        // OP-IMM invalid funct7

resume_2:
    la   s0, finish_pass
    .word 0x04000033        // OP invalid funct7

finish_pass:
    // Write 1 to tohost (0x20000000)
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)

spin:
    j    spin

trap_handler:
    csrr t5, mepc
    addi t5, t5, 4
    csrw mepc, t5
    mret
