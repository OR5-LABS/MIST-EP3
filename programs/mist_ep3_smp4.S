# mist_ep3_smp4.S — 4-HART LR/SC atomic-increment stress for the MIST-EP3 SMP node.
#
# All FOUR harts fetch this same image from shared IMEM and discover their
# identity with the custom MHART instruction.  Each hart then increments a
# SINGLE shared counter in DRAM exactly ITERS times using an LR/SC loop
# (MLR reserve -> add 1 -> MSC store-conditional, retry on failure).  Because
# every store/atomic to the reserved word by ANY hart invalidates that hart's
# reservation (per-hart reservations in mist_ep3_soc), no update can be lost:
# the final counter MUST equal 4*ITERS exactly.
#
# Each hart, after finishing its ITERS increments, atomically fetch-adds 1 to a
# shared "done" barrier counter.  Hart 0 spins until done==4, then checks the
# grand total and writes tohost (1=PASS, 2=FAIL).  Harts 1..3 park forever.
#
# ---------------------------------------------------------------------------
# Custom-0 (opcode 0x0B) R-type: [6:0]=0x0B [11:7]=rd [14:12]=f3 [19:15]=rs1
#                                 [24:20]=rs2 [31:25]=0
#   MHART rd            f3=100   rd = HART_ID
#   MADD  rd,rs2,(rs1)  f3=010   rd = mem[rs1]; mem[rs1] += rs2   (atomic)
#   MLR   rd,(rs1)      f3=011   rd = mem[rs1]; reserve word rs1
#   MSC   rd,rs2,(rs1)  f3=101   resv valid -> mem[rs1]=rs2, rd=0; else rd=1
#
# Hand-assembled encodings used below:
#   MHART x5              (rd=5, f3=100, rs1=0, rs2=0)     = 0x0000428B
#   MLR   x6,(x10)        (rd=6, f3=011, rs1=10)           = 0x0005_330B
#     [31:25]=0 [24:20]=0 [19:15]=10(01010) [14:12]=011 [11:7]=6(00110) [6:0]=0x0B
#   MSC   x8,x7,(x10)     (rd=8, f3=101, rs1=10, rs2=7)
#       = 0000000 00111 01010 101 01000 0001011 = 0x0075_540B
#   MADD  x8,x9,(x28)     (rd=8, f3=010, rs1=28, rs2=9)
#       = 0000000 01001 11100 010 01000 0001011 = 0x009E_240B
# ---------------------------------------------------------------------------
# Shared DRAM layout:
#   0x80000300  counter   (LR/SC increment target; starts 0, tb-zeroed)
#   0x80000310  done       (barrier: each hart fetch-adds 1 when finished)
#
#   ITERS = 8 per hart, 4 harts -> expected counter = 32 = 0x20

    .equ ITERS, 8

    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80007000

    .word 0x0000428B            # MHART x5   ->  x5 = HART_ID (0..3)

    # ---- every hart: LR/SC-increment the shared counter ITERS times -----
    li   x10, 0x80000300        # &counter (shared by all 4 harts)
    li   x20, ITERS             # remaining iterations
loop:
    beqz x20, done_incr
retry:
    .word 0x0005330B            # MLR  x6,(x10):  x6 = mem[counter]; reserve
    addi x6, x6, 1              # x6 = old + 1
    mv   x7, x6                 # x7 = value to store
    .word 0x0075540B            # MSC  x8,x7,(x10): try store; x8=0 ok / 1 fail
    bnez x8, retry              # SC failed (lost the reservation) -> retry
    addi x20, x20, -1
    j    loop

done_incr:
    # ---- barrier: atomically bump the shared done counter ---------------
    li   x28, 0x80000310        # &done
    li   x9, 1
    .word 0x009E240B            # MADD x8,x9,(x28): done += 1 (atomic)

    # non-zero harts park; only hart 0 continues to verify
    bnez x5, park

# ======================================================================
# HART 0 : verifier — wait for all 4 harts, then check the total
# ======================================================================
    li   x28, 0x80000310        # &done
0:  lw   x29, 0(x28)
    li   x7, 4
    bne  x29, x7, 0b            # spin until all 4 harts reported done

    lw   x6, 0(x10)            # final counter
    li   x7, 4*ITERS           # expected grand total = 32
    bne  x6, x7, fail

    li   x12, 0x20000000
    li   x7, 1
    sw   x7, 0(x12)            # tohost = 1 (PASS)
1:  j    1b

fail:
    li   x12, 0x20000000
    li   x7, 2
    sw   x7, 0(x12)            # tohost = 2 (FAIL)
2:  j    2b

park:
3:  j    3b
