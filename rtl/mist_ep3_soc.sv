// ============================================================================
// mist_ep3_soc.sv — "MIST-EP3" (Mount MIST-EP3, the cosmic axis): the OR5 family's
// genuinely MULTI-CORE / SMP-server node.
//
// This is a real SMP substrate, not a single-hart bring-up:
//
//   * NH (2 to 4) mist_ep3_core harts — each a DISTINCT multi-cycle
//     RV32IMAC core (see mist_ep3_core.sv), NOT three_sipp_esr_core.
//   * ONE shared DRAM @0x8000_0000 both harts load/store into.
//   * A shared IMEM @0 both harts fetch the same program from; each discovers
//     its identity with the custom MHART instruction (rd = HART_ID).
//   * A HARDWARE ATOMIC UNIT servicing the custom-0 MTAS / MSWAP / MADD
//     instructions: a single-cycle read-modify-write that the arbiter grants to
//     exactly ONE hart per cycle, so the two harts can never interleave a lock
//     acquisition. This is MIST-EP3's inter-hart synchronisation primitive.
//   * A REAL LR/SC RESERVATION UNIT servicing MLR (load-reserved) and MSC
//     (store-conditional). Each hart has one reservation register {valid,addr}.
//     MLR sets it; MSC succeeds (writes + rd=0) ONLY if the reservation is still
//     valid for the same word, else fails (rd=1, no write). ANY store or atomic
//     to a reserved word — by the OTHER hart or this one — clears that
//     reservation, so an SC that races a concurrent write to the lock word is
//     detected and fails. That is genuine multi-hart synchronisation, not a bus
//     lock: it composes into lock-free CAS/spinlock loops.
//   * A 1-word MAILBOX in the shared aperture for inter-hart hand-off.
//
// Arbitration:  a round-robin arbiter grants the shared data/atomic bus to one
// hart per cycle (dmem_gnt / amo_gnt).  A hart only requests the bus in its
// LOAD / STORE / AMO state, so ordinary compute of the two harts overlaps for
// free and only the memory transactions serialise — Rocket-tile style.
//
// Address map:  IMEM @0 · SMP block @0x1000_0000 · tohost @0x2000_0000 ·
//               DRAM @0x8000_0000.
//   mist_ep3_smp (base 0x1000_0000):
//     +0x08 RW  mbox     — 1-word inter-hart mailbox
//     +0x0C R   status   — bit0 = mbox_pending (set on write, cleared on read)
// ============================================================================
`include "three_sipp_esr_pkg.sv"

module mist_ep3_soc
  import three_sipp_esr_pkg::*;
#(
  parameter int unsigned IMEM_WORDS  = 8192,
  parameter int unsigned DRAM_WORDS  = 8192,
  parameter int unsigned NH          = 4,          // number of harts (2 to 4)
  parameter logic [XLEN-1:0] SMP_BASE    = 32'h1000_0000,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000,
  parameter logic [XLEN-1:0] DRAM_BASE   = 32'h8000_0000,
  parameter logic [XLEN-1:0] RESET_PC    = 32'h0       // hart reset vector
)(
  input  logic              clk,
  input  logic              rst,
  output logic [XLEN-1:0]   tohost,
  output logic              tohost_we,
  // retire trace: hart 0 (the tb only needs one for smoke)
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val,
  // fault report of every hart, see mist_ep3_core.sv
  output logic [NH-1:0]     fault_valid,
  output logic [3:0]        fault_cause [NH],
  output logic [XLEN-1:0]   fault_pc    [NH]
);
  // NUM_HARTS is exposed to software (MMIO +0x4) as the runtime hart count.
  localparam logic [31:0] NUM_HARTS = NH[31:0];
  localparam int HSEL_W = (NH <= 1) ? 1 : $clog2(NH);   // hart-index width

  logic [XLEN-1:0] imem [0:IMEM_WORDS-1];
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1];

  // ==========================================================================
  // Per-hart bus signals
  // ==========================================================================
  logic [XLEN-1:0] h_imem_addr [NH];
  logic [XLEN-1:0] h_imem_rdata[NH];

  logic [XLEN-1:0] h_dmem_addr [NH];
  logic            h_dmem_re   [NH];
  logic            h_dmem_we   [NH];
  logic [3:0]      h_dmem_be   [NH];
  logic [XLEN-1:0] h_dmem_wdata[NH];
  logic [XLEN-1:0] h_dmem_rdata[NH];
  logic            h_dmem_gnt  [NH];
  logic            h_bus_lock  [NH];
  logic            h_snoop_we  [NH];
  logic [XLEN-1:0] h_snoop_addr[NH];

  logic            h_amo_req   [NH];
  logic [2:0]      h_amo_op    [NH];
  logic [XLEN-1:0] h_amo_addr  [NH];
  logic [XLEN-1:0] h_amo_wdata [NH];
  logic [XLEN-1:0] h_amo_rdata [NH];
  logic            h_amo_gnt   [NH];

  logic            h_ret_v [NH];
  logic [XLEN-1:0] h_ret_pc[NH], h_ret_ins[NH], h_ret_val[NH];
  logic            h_ret_we[NH];
  logic [4:0]      h_ret_rd[NH];

  // ==========================================================================
  // Two harts
  // ==========================================================================
  genvar gi;
  generate
    for (gi = 0; gi < NH; gi = gi + 1) begin : g_hart
      mist_ep3_core #(
        .HART_ID (gi[XLEN-1:0]),
        .RESET_PC(RESET_PC)
      ) u_hart (
        .clk(clk), .rst(rst),
        .imem_addr (h_imem_addr[gi]),  .imem_rdata(h_imem_rdata[gi]),
        .dmem_addr (h_dmem_addr[gi]),  .dmem_re(h_dmem_re[gi]),
        .dmem_we   (h_dmem_we[gi]),    .dmem_be(h_dmem_be[gi]),
        .dmem_wdata(h_dmem_wdata[gi]), .dmem_rdata(h_dmem_rdata[gi]),
        .dmem_gnt  (h_dmem_gnt[gi]),   .bus_lock(h_bus_lock[gi]),
        .snoop_we  (h_snoop_we[gi]),   .snoop_addr(h_snoop_addr[gi]),
        .amo_req   (h_amo_req[gi]),    .amo_op(h_amo_op[gi]),
        .amo_addr  (h_amo_addr[gi]),   .amo_wdata(h_amo_wdata[gi]),
        .amo_rdata (h_amo_rdata[gi]),  .amo_gnt(h_amo_gnt[gi]),
        .retire_valid(h_ret_v[gi]),  .retire_pc(h_ret_pc[gi]),
        .retire_instr(h_ret_ins[gi]),.retire_rd_we(h_ret_we[gi]),
        .retire_rd(h_ret_rd[gi]),    .retire_rd_val(h_ret_val[gi]),
        .fault_valid(fault_valid[gi]), .fault_cause(fault_cause[gi]), .fault_pc(fault_pc[gi])
      );
    end
  endgenerate

  // hart 0 retire trace out to the tb
  assign retire_valid  = h_ret_v[0];
  assign retire_pc     = h_ret_pc[0];
  assign retire_instr  = h_ret_ins[0];
  assign retire_rd_we  = h_ret_we[0];
  assign retire_rd     = h_ret_rd[0];
  assign retire_rd_val = h_ret_val[0];

  // ==========================================================================
  // Shared IMEM (read-only, per-hart fetch port) — combinational
  // ==========================================================================
  generate
    for (gi = 0; gi < NH; gi = gi + 1) begin : g_ifetch
      wire [$clog2(IMEM_WORDS)-1:0] iidx =
             h_imem_addr[gi][$clog2(IMEM_WORDS)+1:2];
      assign h_imem_rdata[gi] = imem[iidx];
    end
  endgenerate

  // ==========================================================================
  // Round-robin arbiter for the shared data/atomic bus — generic over NH harts.
  //   A hart "wants" the bus if it is doing a load, store, or atomic.  Grant to
  //   exactly ONE hart per cycle; the granted hart's request is handled
  //   combinationally this cycle (single-cycle memory) so it advances.
  //
  //   Fairness: a rotating priority pointer `rr` names the hart that gets first
  //   dibs.  We scan NH harts starting at rr (rr, rr+1, …, wrapping) and grant
  //   the first that wants the bus.  After any grant, rr advances past the
  //   granted hart, so no hart can starve another — round-robin across all NH.
  // ==========================================================================
  logic [NH-1:0]        want;       // per-hart bus request
  logic [HSEL_W-1:0]    rr;         // rotating priority pointer
  logic [NH-1:0]        gnt;        // one-hot grant (at most one bit set)
  logic [HSEL_W-1:0]    sel_idx;    // index of the granted hart (0 if none)

  always_comb begin
    for (int h = 0; h < NH; h = h + 1)
      want[h] = h_dmem_re[h] | h_dmem_we[h] | h_amo_req[h];
  end

  // Scan NH harts in priority order rr, rr+1, …, rr+NH-1 (wrapping) and grant
  // the FIRST that wants the bus.  We iterate the offset k from high to low so
  // that k=0 (the pointer itself, highest priority) is evaluated LAST and wins
  // any tie.  Index arithmetic is kept on plain `int` to avoid width/modulo
  // surprises, and gnt/sel_idx are assigned from that resolved integer index.
  //
  //   Bus lock: a hart doing a standard RV32A read-modify-write (LOAD beat then
  //   STORE beat) asserts bus_lock for the pair.  While a lock is held the
  //   arbiter only ever grants the locking hart, so no other hart can write the
  //   word between the two beats — that is what makes AMO<op>.W indivisible on
  //   the shared bus.  The lock lasts at most two bus beats, so it cannot
  //   starve the others.
  logic             lock_held;
  logic [HSEL_W-1:0] lock_hart;
  wire              lock_active = lock_held && h_bus_lock[lock_hart];

  logic        found;
  int unsigned cidx;
  always_comb begin
    gnt     = '0;
    sel_idx = '0;
    found   = 1'b0;
    if (lock_active) begin
      // locked: only the lock owner may be granted
      if (want[lock_hart]) begin
        gnt[lock_hart] = 1'b1;
        sel_idx        = lock_hart;
        found          = 1'b1;
      end
    end else begin
      for (int k = NH-1; k >= 0; k = k - 1) begin
        cidx = (int'(rr) + k) % NH;      // candidate hart index (wrapped)
        if (want[cidx]) begin
          gnt     = '0;
          gnt[cidx] = 1'b1;
          sel_idx = cidx[HSEL_W-1:0];
          found   = 1'b1;
        end
      end
    end
    if (!found) gnt = '0;
  end

  // Every grant decides about the lock anew: a hart that is granted with bus_lock
  // set owns the bus from the next cycle on, also when the previous owner has only
  // just finished. (The owner's write beat sets it once more; the owner lowers
  // bus_lock in the next cycle, so this does not hold anybody up.)
  always_ff @(posedge clk) begin
    if (rst) begin
      lock_held <= 1'b0;
      lock_hart <= '0;
    end else if (|gnt) begin
      lock_held <= h_bus_lock[sel_idx];
      lock_hart <= sel_idx;
    end else if (!lock_active) begin
      lock_held <= 1'b0;
    end
  end

  // advance the round-robin pointer past the granted hart after a grant, so the
  // next cycle a different hart leads — genuine NH-way fairness.
  always_ff @(posedge clk) begin
    if (rst) rr <= '0;
    else if (|gnt) rr <= (sel_idx == HSEL_W'(NH-1)) ? '0 : (sel_idx + 1'b1);
  end

  // per-hart grant lines (masked by what kind of transaction the hart wants)
  generate
    for (gi = 0; gi < NH; gi = gi + 1) begin : g_gnt
      assign h_dmem_gnt[gi] = gnt[gi] & (h_dmem_re[gi] | h_dmem_we[gi]);
      assign h_amo_gnt[gi]  = gnt[gi] & h_amo_req[gi];
    end
  endgenerate

  // selected master this cycle (mux the granted hart's request onto the bus)
  wire            any_gnt  = |gnt;
  wire [XLEN-1:0] sel_addr = h_dmem_addr [sel_idx];
  wire            sel_re   = any_gnt & h_dmem_re   [sel_idx];
  wire            sel_we   = any_gnt & h_dmem_we   [sel_idx];
  wire [3:0]      sel_be   = h_dmem_be   [sel_idx];
  wire [XLEN-1:0] sel_wd   = h_dmem_wdata[sel_idx];

  wire            sel_amo_req  = any_gnt & h_amo_req[sel_idx];
  wire [2:0]      sel_amo_op   = h_amo_op   [sel_idx];
  wire [XLEN-1:0] sel_amo_addr = h_amo_addr [sel_idx];
  wire [XLEN-1:0] sel_amo_wd   = h_amo_wdata[sel_idx];

  // ==========================================================================
  // Address decode on the SELECTED transaction
  // ==========================================================================
  wire in_dram = (sel_addr >= DRAM_BASE) &&
                 (sel_addr <  DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        sel_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire in_smp  = (sel_addr[31:16] == SMP_BASE[31:16]);
  wire [3:0] smp_off = sel_addr[3:0];

  // atomic transaction targets DRAM (shared lock words live there)
  wire [$clog2(DRAM_WORDS)-1:0] amo_idx =
        sel_amo_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];

  // ==========================================================================
  // LR/SC reservation unit — one reservation per hart {valid, word-address}.
  //   MLR (amo_op==3'b011): set this hart's reservation to the accessed word.
  //   MSC (amo_op==3'b101): succeed iff this hart's reservation is still valid
  //                         AND points at this word; then write rs2.
  //   ANY store or successful atomic to a reserved word clears that hart's
  //   reservation (see the reservation-maintenance block below), so a racing
  //   write between another hart's MLR and MSC makes that MSC fail.
  // The reservation is tracked at word granularity (address >> 2).
  // ==========================================================================
  logic            resv_valid [NH];
  logic [XLEN-3:0] resv_addr  [NH];   // word address (full 32-bit >> 2)

  // which hart is issuing the granted atomic this cycle
  wire [HSEL_W-1:0] amo_hart     = sel_idx;           // granted hart index
  wire             is_lr         = sel_amo_req & (sel_amo_op == 3'b011);
  wire             is_sc         = sel_amo_req & (sel_amo_op == 3'b101);
  wire [XLEN-3:0]  sel_amo_word  = sel_amo_addr[XLEN-1:2];

  // SC succeeds iff the issuing hart's reservation is valid for THIS word
  wire sc_success = is_sc & resv_valid[amo_hart] &
                    (resv_addr[amo_hart] == sel_amo_word);

  // ==========================================================================
  // SMP mailbox block
  // ==========================================================================
  logic [31:0] mbox;
  logic        mbox_pending;

  wire [31:0] smp_rdata =
        (smp_off == 4'h4) ? NUM_HARTS               :
        (smp_off == 4'h8) ? mbox                     :
        (smp_off == 4'hC) ? {31'b0, mbox_pending}    : 32'h0;

  // ordinary load return to the selected hart
  wire [XLEN-1:0] rd_word =
        in_dram ? dram[dram_idx] :
        in_smp  ? smp_rdata      : 32'h0;

  // atomic OLD value (read from DRAM at the atomic address).
  // Outside the shared memory it reads zero and writes nothing.
  wire [XLEN-1:0] amo_old = in_dram ? dram[amo_idx] : 32'h0;

  // Value returned to the issuing hart's rd:
  //   MSC  -> 0 on success, 1 on failure (SC-style status)
  //   all others (MTAS/MSWAP/MADD/MLR) -> the OLD memory word
  wire [XLEN-1:0] amo_result = is_sc ? (sc_success ? 32'h0 : 32'h1) : amo_old;

  // ALL harts see the same single-ported read-data mux for both the ordinary
  // load path (rd_word) and the atomic path (amo_result); only the arbiter-
  // granted hart actually consumes it that cycle (its dmem_gnt/amo_gnt is high).
  // Driving every hart's port (not just [0]/[1]) is essential for NH>2 — an
  // undriven port would return Z into a granted hart's captured result.
  generate
    for (gi = 0; gi < NH; gi = gi + 1) begin : g_rdata
      assign h_dmem_rdata[gi] = rd_word;
      assign h_amo_rdata [gi] = amo_result;
    end
  endgenerate

  // does this atomic actually write memory?  MLR never writes; MSC writes only
  // on success; MTAS/MSWAP/MADD always write.
  wire amo_writes = sel_amo_req &&
                    (sel_amo_op != 3'b011) &&        // not MLR
                    (!is_sc || sc_success);          // SC only if it succeeds

  // atomic new value to write back
  logic [XLEN-1:0] amo_new;
  always_comb begin
    unique case (sel_amo_op)
      3'b000:  amo_new = 32'h1;              // MTAS: set to 1
      3'b001:  amo_new = sel_amo_wd;         // MSWAP: store rs2
      3'b010:  amo_new = amo_old + sel_amo_wd;// MADD: fetch-add
      3'b101:  amo_new = sel_amo_wd;         // MSC (on success): store rs2
      default: amo_new = amo_old;            // MLR: value irrelevant (no write)
    endcase
  end

  // ==========================================================================
  // Store write-data merge (byte enables) for ordinary stores to DRAM
  // ==========================================================================
  wire [XLEN-1:0] cur = dram[dram_idx];
  wire [XLEN-1:0] merged = {
    sel_be[3] ? sel_wd[31:24] : cur[31:24],
    sel_be[2] ? sel_wd[23:16] : cur[23:16],
    sel_be[1] ? sel_wd[15:8]  : cur[15:8],
    sel_be[0] ? sel_wd[7:0]   : cur[7:0]
  };

  // a read of the mailbox consumes the doorbell
  wire mbox_read = sel_re & in_smp & (smp_off == 4'h8);

  // ==========================================================================
  // Write snoop — broadcast every committed DRAM write to the OTHER harts so
  // that each hart's own LR.W reservation (the standard RV32A pair lives
  // inside mist_ep3_core, not in the reservation unit above) is invalidated when
  // somebody else writes the reserved word.  The writing hart is masked out:
  // its own store already clears its reservation in the core.
  // ==========================================================================
  wire            wr_commit = (in_dram & amo_writes) | sel_we;     // the mailbox can be reserved too
  wire [XLEN-1:0] wr_addr   = amo_writes ? sel_amo_addr : sel_addr;
  generate
    for (gi = 0; gi < NH; gi = gi + 1) begin : g_snoop
      assign h_snoop_we  [gi] = wr_commit && (sel_idx != gi[HSEL_W-1:0]);
      assign h_snoop_addr[gi] = wr_addr;
    end
  endgenerate

  logic            tohost_we_r;
  logic [XLEN-1:0] tohost_r;
  assign tohost    = tohost_r;
  assign tohost_we = tohost_we_r;

  // ==========================================================================
  // Single shared memory write port — one transaction per cycle (arbitrated)
  // ==========================================================================
  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (rst) begin
      mbox         <= 32'h0;
      mbox_pending <= 1'b0;
      for (int h = 0; h < NH; h = h + 1) resv_valid[h] <= 1'b0;
    end else begin
      if (mbox_read) mbox_pending <= 1'b0;

      // ---- LR/SC reservation maintenance -----------------------------------
      // MLR sets the issuing hart's reservation.
      if (is_lr && in_dram) begin
        resv_valid[amo_hart] <= 1'b1;
        resv_addr [amo_hart] <= sel_amo_word;
      end
      // ANY committed write to a word invalidates every reservation that
      // targets that word (this is what makes SC race-detecting across harts).
      // A committed write is: an ordinary DRAM store, or an atomic that writes
      // (MTAS/MSWAP/MADD/successful-MSC).
      if (amo_writes && in_dram) begin
        for (int h = 0; h < NH; h = h + 1)
          if (resv_valid[h] && (resv_addr[h] == sel_amo_word))
            resv_valid[h] <= 1'b0;
      end else if (sel_we && in_dram) begin
        for (int h = 0; h < NH; h = h + 1)
          if (resv_valid[h] && (resv_addr[h] == sel_addr[XLEN-1:2]))
            resv_valid[h] <= 1'b0;
      end

      // ---- atomic read-modify-write (highest priority: indivisible) --------
      if (amo_writes && in_dram) begin
        dram[amo_idx] <= amo_new;
      end
      // ---- ordinary store --------------------------------------------------
      else if (sel_we) begin
        if (in_dram) begin
          dram[dram_idx] <= merged;
        end else if (in_smp && smp_off == 4'h8) begin
          for (int b = 0; b < 4; b = b + 1) if (sel_be[b]) mbox[8*b +: 8] <= sel_wd[8*b +: 8];
          mbox_pending <= 1'b1;
        end else if (in_smp && smp_off == 4'hC) begin
          mbox_pending <= 1'b0;
        end else if (sel_addr == TOHOST_ADDR) begin
          tohost_r    <= sel_wd;
          tohost_we_r <= 1'b1;
        end
      end
    end
  end
endmodule
