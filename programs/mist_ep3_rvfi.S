# mist_ep3_rvfi.S — single-hart directed program for the MIST-EP3 RVFI testbench.
#
# Only hart 0 semantics are exercised (the RVFI harness instantiates ONE
# mist_ep3_core with grant tied high).  It deliberately walks every retirement
# class the single-channel RVFI must trace correctly:
#   * ALU reg/imm (add/sub/and/or/xor/sll/srl/sra/slt), LUI, AUIPC
#   * taken & not-taken branches, JAL, JALR
#   * loads  (LW / LH / LHU / LB / LBU)  from shared DRAM
#   * stores (SW / SH / SB) to shared DRAM  -> exercises rvfi_mem_wmask/wdata
#   * an x0-destination op (rd==0 must retire with wdata==0)
#   * a loop with hundreds of retirements so the invariants are checked at scale
#
# Ends by writing tohost=1 (PASS marker for the harness) then parking.

    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80007000

    # ---- ALU immediate / register class -----------------------------------
    li   x1, 0x123
    li   x2, 0x456
    add  x3, x1, x2            # 0x579
    sub  x4, x2, x1            # 0x333
    and  x5, x1, x2            # 0x002
    or   x6, x1, x2            # 0x577
    xor  x7, x1, x2            # 0x575
    sll  x8, x1, x2            # shift by x2[4:0]
    srl  x9, x2, x1
    sra  x10, x2, x1
    slt  x11, x1, x2           # 1
    slti x12, x1, 0x400        # 1
    lui  x13, 0xABCDE          # 0xABCDE000
    auipc x14, 0x1             # pc + 0x1000

    # ---- x0 destination: must retire with rd_addr==0, wdata==0 ------------
    addi x0, x1, 0x7FF         # writes to x0 -> discarded

    # ---- store / load round-trip through DRAM ----------------------------
    li   x15, 0x80000100       # scratch base in DRAM
    li   x16, 0xDEADBEEF
    sw   x16, 0(x15)           # SW: full word
    lw   x17, 0(x15)           # LW: read it back -> 0xDEADBEEF
    lh   x18, 0(x15)           # LH: sign-extend low half (0xFFFFBEEF)
    lhu  x19, 2(x15)           # LHU: upper half (0x0000DEAD)
    lb   x20, 0(x15)           # LB: sign-extend low byte (0xFFFFFFEF)
    lbu  x21, 3(x15)           # LBU: top byte (0x000000DE)

    li   x16, 0x1234
    sh   x16, 8(x15)           # SH: half-word store
    lhu  x22, 8(x15)           # -> 0x1234

    li   x16, 0x77
    sb   x16, 16(x15)          # SB: byte store
    lbu  x23, 16(x15)          # -> 0x77

    # ---- branches: taken and not-taken -----------------------------------
    li   x24, 5
    li   x25, 5
    beq  x24, x25, 1f          # taken
    li   x26, 0xBAD            # skipped
1:  bne  x24, x25, 2f          # NOT taken -> fall through
    li   x27, 0                # executed
2:  blt  x24, x25, 3f          # NOT taken (5 < 5 false)
    addi x27, x27, 1           # executed
3:

    # ---- JAL / JALR ------------------------------------------------------
    jal  x28, subr             # link in x28, jump to subr
    j    after                 # returned here after subr's JALR
subr:
    addi x5, x0, 0x2A          # do a little work
    jalr x0, 0(x28)            # return via JALR (x0 <- link discarded)
after:

    # ---- retirement-count loop: ~100 iterations, lots of retirements -----
    li   x29, 100
loop:
    addi x29, x29, -1          # decrement
    add  x30, x30, x1          # accumulate
    bnez x29, loop             # branch back until zero

    # ---- PASS ------------------------------------------------------------
    li   x12, 0x20000000
    li   x7, 1
    sw   x7, 0(x12)            # tohost = 1  (PASS)
park:
    j    park
