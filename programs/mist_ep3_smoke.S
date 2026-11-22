# mist_ep3_smoke.S — SMP self-test for the MIST-EP3 dual-hart / HPC node.
#
# BOTH harts fetch this same image from the shared IMEM and split on their
# hardware hart-id (read with the custom MHART instruction).  They then
# synchronise through shared DRAM + the custom hardware atomics and the MMIO
# mailbox, exercising every MIST-EP3 specialty instruction with hand-computed
# expected values.  Only hart 0, after observing hart 1's contribution, writes
# tohost (1 => PASS, 2 => FAIL).
#
# ---------------------------------------------------------------------------
# Custom-0 (opcode 0x0B) specialty instructions, encoded here by hand as .word
# (the toolchain has no mnemonics for them).  R-type layout:
#   [6:0]=0x0B [11:7]=rd [14:12]=funct3 [19:15]=rs1 [24:20]=rs2 [31:25]=0
#
#   MHART rd            funct3=100   rd = HART_ID
#   MTAS  rd,(rs1)      funct3=000   rd = mem[rs1]; mem[rs1] = 1
#   MSWAP rd,rs2,(rs1)  funct3=001   rd = mem[rs1]; mem[rs1] = rs2
#   MADD  rd,rs2,(rs1)  funct3=010   rd = mem[rs1]; mem[rs1] = mem[rs1]+rs2
#
#   Hand-computed encodings used below:
#     MHART x5            = 0x0000428B   (rd=5,  f3=100, rs1=0,  rs2=0)
#     MADD  x6,x7,(x10)   = 0x0075230B   (rd=6,  f3=010, rs1=10, rs2=7)
#     MTAS  x6,(x11)      = 0x0005830B   (rd=6,  f3=000, rs1=11, rs2=0)
# ---------------------------------------------------------------------------
# Shared DRAM layout:
#   0x80000210  counter  (fetch-add target; starts 0, tb-zeroed)
#   0x80000220  h1_done  (hart1 sets to 1 when its work is committed)
#   0x80000230  tas_lock (test-and-set lock word; starts 0)

    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80007000

    # discover our hart identity via the custom MHART instruction -> x5
    .word 0x0000428B            # MHART x5   ->  x5 = HART_ID
    bnez x5, hart1              # x5 != 0 -> hart 1 path

# ======================================================================
# HART 0 : the MONITOR
#   1) wait for hart 1 to commit (shared DRAM h1_done == 1)
#   2) atomically fetch-add 1 to the shared counter
#   3) verify counter == 0x101  (0x100 from hart1 + 0x1 from us)
#   4) verify mailbox == 0xBEEF (inter-hart hand-off)
#   5) test-and-set the lock: old must be 0, and a re-read must show 1
# ======================================================================
hart0:
    li   x10, 0x80000210        # &counter
    li   x28, 0x80000220        # &h1_done

    # ---- (1) spin until hart 1 signals completion ----------------------
0:  lw   x29, 0(x28)
    beqz x29, 0b                # wait for h1_done == 1

    # ---- (2) atomic fetch-add 1 to the shared counter ------------------
    li   x7, 1
    .word 0x0075230B            # MADD x6,x7,(x10):  x6=old; counter += 1

    # ---- (3) counter must now read 0x101 -------------------------------
    lw   x6, 0(x10)
    li   x7, 0x101
    bne  x6, x7, fail

    # ---- (4) mailbox hand-off must be 0xBEEF ---------------------------
    li   x12, 0x10000000        # SMP block base
    lw   x6, 8(x12)             # mbox
    li   x7, 0xBEEF
    bne  x6, x7, fail

    # ---- (5) test-and-set the lock: old==0, then lock reads 1 ----------
    li   x11, 0x80000230        # &tas_lock
    .word 0x0005830B            # MTAS x6,(x11):  x6=old(=0); lock=1
    bnez x6, fail               # old must have been 0
    lw   x6, 0(x11)
    li   x7, 1
    bne  x6, x7, fail           # lock word must now be 1

    # ==================================================================
    # SPECIALTY EDGE CASES (hart 0, single-hart deterministic)
    #   Custom encodings (R-type, rd=14,rs1=13,rs2=15):
    #     MSWAP x14,x15,(x13) = 0x00F6970B  (f3=001)
    #     MTAS  x14,(x13)     = 0x0006870B  (f3=000)
    #     MADD  x14,x15,(x13) = 0x00F6A70B  (f3=010)
    # ==================================================================

    # ---- EC1: MSWAP atomic swap -----------------------------------------
    # seed mem[0x80000240]=0xCAFE ; swap in 0xD00D ; old must be 0xCAFE,
    # word must become 0xD00D.
    li   x13, 0x80000240        # &swap_word
    li   x14, 0xCAFE
    sw   x14, 0(x13)            # seed = 0xCAFE
    li   x15, 0xD00D            # new payload
    .word 0x00F6970B            # MSWAP x14,x15,(x13): x14=old; mem=0xD00D
    li   x7, 0xCAFE
    bne  x14, x7, fail          # old must equal the seed
    lw   x14, 0(x13)
    li   x7, 0xD00D
    bne  x14, x7, fail          # word must now hold the swapped-in value

    # ---- EC2: MTAS idempotency on an already-set lock -------------------
    # tas_lock is already 1 (from check 5).  A second MTAS must return
    # old==1 and leave the word ==1 (set is idempotent, no clobber).
    li   x13, 0x80000230        # &tas_lock (currently 1)
    .word 0x0006870B            # MTAS x14,(x13): x14=old(=1); lock stays 1
    li   x7, 1
    bne  x14, x7, fail          # old must have been 1
    lw   x14, 0(x13)
    bne  x14, x7, fail          # lock word must still be 1

    # ---- EC3: MADD checksum carry across a byte/half boundary ----------
    # seed mem[0x80000250]=0x0000FFFF ; fetch-add 1 ; old must be 0xFFFF,
    # word must become 0x00010000 (carry propagates out of the low half).
    li   x13, 0x80000250        # &carry_word
    li   x14, 0xFFFF
    sw   x14, 0(x13)            # seed = 0x0000FFFF
    li   x15, 1
    .word 0x00F6A70B            # MADD x14,x15,(x13): x14=old; mem += 1
    li   x7, 0xFFFF
    bne  x14, x7, fail          # old must be 0x0000FFFF
    lw   x14, 0(x13)
    li   x7, 0x10000
    bne  x14, x7, fail          # word must have carried to 0x00010000

    # ==================================================================
    # LR/SC SPECIALTY (hart 0, deterministic).  New custom-0 ops:
    #   MLR rd,(rs1)      f3=011  rd=mem[rs1]; set reservation on rs1
    #   MSC rd,rs2,(rs1)  f3=101  reservation valid  -> mem[rs1]=rs2, rd=0
    #                             reservation broken -> (no write),   rd=1
    #   Encodings (rd=14, rs1=13, rs2=15):
    #     MLR x14,(x13)     = 0x0006B70B
    #     MSC x14,x15,(x13) = 0x00F6D70B
    # ==================================================================

    # ---- LRSC1: LR then matching SC succeeds ---------------------------
    # seed mem[0x80000260]=0 ; MLR -> old=0, reserve ; MSC 1 -> success:
    # rd(x14)=0, word becomes 1.
    li   x13, 0x80000260        # &lrsc_word
    li   x14, 0
    sw   x14, 0(x13)            # seed = 0
    .word 0x0006B70B            # MLR  x14,(x13): x14=old(=0); reserve
    bnez x14, fail              # loaded old value must be 0
    li   x15, 1
    .word 0x00F6D70B            # MSC  x14,x15,(x13): success -> x14=0, mem=1
    bnez x14, fail              # SC status must be 0 (success)
    lw   x14, 0(x13)
    li   x7, 1
    bne  x14, x7, fail          # word must now be 1 (SC wrote it)

    # ---- LRSC2 (NEGATIVE CONTROL): SC with no live reservation fails ---
    # The reservation was consumed by LRSC1's successful SC.  A bare MSC now
    # (no preceding MLR) MUST fail: rd=1 and the word is left unchanged.
    li   x15, 0x55              # would-be new value
    .word 0x00F6D70B            # MSC  x14,x15,(x13): NO reservation -> fail
    li   x7, 1
    bne  x14, x7, fail          # SC status must be 1 (failure)
    lw   x14, 0(x13)
    li   x7, 1
    bne  x14, x7, fail          # word must STILL be 1 (0x55 was NOT stored)

    # ---- LRSC3: intervening write to the reserved word breaks SC -------
    # This is the inter-hart race guarantee, shown deterministically:
    #   MLR reserves the word; an ordinary store to the SAME word clears the
    #   reservation; the following MSC must then FAIL and not overwrite.
    li   x13, 0x80000270        # &race_word
    li   x14, 0x11
    sw   x14, 0(x13)            # seed = 0x11
    .word 0x0006B70B            # MLR  x14,(x13): x14=0x11; reserve
    li   x7, 0x11
    bne  x14, x7, fail          # old must be 0x11
    li   x14, 0x22
    sw   x14, 0(x13)            # INTERVENING write -> invalidates reservation
    li   x15, 0x99
    .word 0x00F6D70B            # MSC  x14,x15,(x13): reservation gone -> fail
    li   x7, 1
    bne  x14, x7, fail          # SC status must be 1 (failure)
    lw   x14, 0(x13)
    li   x7, 0x22
    bne  x14, x7, fail          # word must hold the intervening 0x22, NOT 0x99

    # ---- LRSC4: consume hart 1's LR/SC-published payload ---------------
    # Genuine 2-hart producer/consumer THROUGH LR/SC:
    #   hart 1 wrote payload 0xC0DE to 0x80000280, then set flag 0x80000290
    #   to 1 with an LR/SC (store-conditional release).  hart 0 spun on
    #   h1_done above, so the release is already visible; read + check.
    li   x28, 0x80000290        # &lrsc_flag  (hart1's SC target)
    lw   x29, 0(x28)
    li   x7, 1
    bne  x29, x7, fail          # flag published by hart1's SC must be 1
    li   x28, 0x80000280        # &lrsc_payload
    lw   x29, 0(x28)
    li   x7, 0xC0DE
    bne  x29, x7, fail          # payload delivered through shared mem must match

    # all checks passed
    li   x12, 0x20000000
    li   x7, 1
    sw   x7, 0(x12)             # tohost = 1  (PASS)
1:  j    1b

fail:
    li   x12, 0x20000000
    li   x7, 2
    sw   x7, 0(x12)            # tohost = 2  (FAIL)
2:  j    2b

# ======================================================================
# HART 1 : the WORKER / PRODUCER
#   1) atomically fetch-add 0x100 to the shared counter
#   2) post 0xBEEF into the MMIO mailbox
#   3) LR/SC PRODUCE: write payload 0xC0DE to shared DRAM, then publish the
#      release flag with a store-conditional loop (retry until SC succeeds).
#   4) publish h1_done = 1 in shared DRAM (release, seen by hart 0)
#   then park forever (never touches tohost)
#
#   MLR/MSC encodings for hart1 (rd=6, rs1=28, rs2=7):
#     MLR x29,(x28)   = 0x000E3E8B   (rd=29, f3=011, rs1=28)
#     MSC x6,x7,(x28) = 0x007E530B   (rd=6,  f3=101, rs1=28, rs2=7)
# ======================================================================
hart1:
    li   x10, 0x80000210        # &counter

    # ---- (1) atomic fetch-add 0x100 ------------------------------------
    li   x7, 0x100
    .word 0x0075230B            # MADD x6,x7,(x10):  counter += 0x100

    # ---- (2) post the mailbox message ----------------------------------
    li   x12, 0x10000000
    li   x7, 0xBEEF
    sw   x7, 8(x12)             # mbox = 0xBEEF

    # ---- (3) LR/SC produce: payload first, then flag via store-cond ----
    li   x28, 0x80000280        # &lrsc_payload
    li   x7, 0xC0DE
    sw   x7, 0(x28)             # payload = 0xC0DE (data before flag)
    li   x28, 0x80000290        # &lrsc_flag
4:  .word 0x000E3E8B            # MLR x29,(x28): reserve the flag word
    li   x7, 1
    .word 0x007E530B            # MSC x6,x7,(x28): try to store flag=1
    bnez x6, 4b                 # if SC failed (x6==1), retry the LR/SC loop

    # ---- (4) release: publish completion in shared DRAM ----------------
    li   x28, 0x80000220
    li   x7, 1
    sw   x7, 0(x28)            # h1_done = 1

3:  j    3b                     # park
