# mist_ep3_lrsc_std.S — 4-HART stress for the STANDARD RV32A LR.W / SC.W pair.
#
# Same shape as mist_ep3_smp4.S, but it uses the standard RISC-V atomics that
# mist_ep3_core implements over the ordinary data bus (lr.w / sc.w / amoadd.w)
# instead of MIST-EP3's custom-0 MLR / MSC / MADD instructions, which are serviced
# by the reservation unit inside mist_ep3_soc.
#
# All FOUR harts increment ONE shared counter in DRAM exactly ITERS times with
# an LR.W/SC.W loop.  The RISC-V spec requires an SC.W to fail if another hart
# wrote the reserved word after the LR.W, so no update may be lost and the final
# counter MUST equal 4*ITERS.  If a hart's reservation is not invalidated by
# another hart's write, two harts read the same value, both SCs succeed and the
# total comes out short — which is exactly what this program detects.
#
# Hart identity comes from the custom MHART instruction (MIST-EP3 has no CSRs):
#   MHART x5   (rd=5, f3=100, rs1=0, rs2=0) = 0x0000428B
#
# Shared DRAM layout (same as mist_ep3_smp4.S so tb_mist_ep3_smp4 reports it):
#   0x80000300  counter  (LR/SC increment target; starts 0, tb-zeroed)
#   0x80000310  done     (barrier: each hart amoadd.w's 1 when finished)
#
#   ITERS = 8 per hart, 4 harts -> expected counter = 32 = 0x20

    .equ ITERS, 8

    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80007000

    .word 0x0000428B            # MHART x5   ->  x5 = HART_ID (0..3)

    # ---- every hart: LR.W/SC.W-increment the shared counter ITERS times --
    li   x10, 0x80000300        # &counter (shared by all 4 harts)
    li   x20, ITERS             # remaining iterations
loop:
    beqz x20, done_incr
retry:
    lr.w  x6, (x10)             # x6 = mem[counter]; reserve the word
    addi  x6, x6, 1             # x6 = old + 1
    sc.w  x8, x6, (x10)         # store-conditional; x8 = 0 ok / 1 failed
    bnez  x8, retry             # lost the reservation -> retry
    addi x20, x20, -1
    j    loop

done_incr:
    # ---- barrier: atomically bump the shared done counter ---------------
    li   x28, 0x80000310        # &done
    li   x9, 1
    amoadd.w x8, x9, (x28)      # done += 1 (atomic read-modify-write)

    # non-zero harts park; only hart 0 continues to verify
    bnez x5, park

# ======================================================================
# HART 0 : verifier — wait for all 4 harts, then check the total
# ======================================================================
    li   x28, 0x80000310        # &done
0:  lw   x29, 0(x28)
    li   x7, 4
    bne  x29, x7, 0b            # spin until all 4 harts reported done

    lw   x6, 0(x10)             # final counter
    li   x7, 4*ITERS            # expected grand total = 32
    bne  x6, x7, fail

    li   x12, 0x20000000
    li   x7, 1
    sw   x7, 0(x12)             # tohost = 1 (PASS)
1:  j    1b

fail:
    li   x12, 0x20000000
    li   x7, 2
    sw   x7, 0(x12)             # tohost = 2 (FAIL)
2:  j    2b

park:
3:  j    3b
