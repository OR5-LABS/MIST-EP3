// ============================================================================
// tb_mist_ep3_rvfi.sv — self-checking RVFI testbench for the multi-cycle MIST-EP3 hart.
//   vvp sim/tb_mist_ep3_rvfi +IMEM=programs/build/mist_ep3_rvfi.hex
//
// MIST-EP3's SoC (mist_ep3_soc.sv) is a dual-hart SMP node whose retire trace is
// shaped for the atomic/mailbox smoke.  For a clean SINGLE-CHANNEL RVFI check
// we instantiate ONE mist_ep3_core directly against a flat RAM (grant tied high,
// AMO bus emulated) — exactly the way compliance_soc.sv drives MIST-EP3 — and run a
// directed single-hart program (mist_ep3_rvfi.S) that exercises ALU/branch/jump/
// load/store retirements.  MIST-EP3 retires one instruction at a time (its FSM
// commits in S_WB), so one RVFI channel is complete.
//
// Checked invariants (riscv-formal core set) on every rvfi_valid:
//   (a) rvfi_order increments by exactly 1 per retire.
//   (b) rvfi_rd_addr==0  =>  rvfi_rd_wdata==0.
//   (c) PC continuity: prev rvfi_pc_wdata == this rvfi_pc_rdata (no traps here).
//   (d) rvfi_insn matches the instruction actually in memory at rvfi_pc_rdata.
//   (e) on a store, rvfi_mem_wmask/addr/wdata reflect the committed write
//       (re-read the RAM word under the mask and compare).
// Also: rvfi_insn is never X.
// tohost==1 with zero errors and >0 retirements => "RVFI: PASS".
// ============================================================================
`timescale 1ns/1ps
`include "three_sipp_esr_pkg.sv"

module tb_mist_ep3_rvfi
  import three_sipp_esr_pkg::*;
;
  localparam int AW = 15;                 // 2^15 words = 128KB flat RAM
  localparam logic [31:0] TOHOST_ADDR = 32'h2000_0000;

  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;

  // ---- flat word RAM: serves both IMEM @0 and DRAM @0x80000000 -------------
  // The upper address bits are ignored (masked to AW words), so 0x0000_0100
  // and 0x8000_0100 alias the same low RAM — the directed program keeps its
  // code low and its data in the 0x8000_01xx window, which do not collide.
  logic [31:0] ram [0:(1<<AW)-1];
  wire [AW-1:0] imem_idx;
  wire [AW-1:0] dmem_idx;

  // ---- core <-> memory wires -----------------------------------------------
  wire [31:0] imem_addr, imem_rdata;
  wire [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  wire        dmem_re, dmem_we;
  wire [3:0]  dmem_be;

  assign imem_idx = imem_addr[AW+1:2];
  assign dmem_idx = dmem_addr[AW+1:2];
  assign imem_rdata = ram[imem_idx];
  assign dmem_rdata = ram[dmem_idx];

  // AMO bus: idle for this directed program; grant immediately so the core can
  // never stall if it were exercised (mirrors compliance_soc's mist_ep3 block).
  wire        amo_req; wire [2:0] amo_op;
  wire [31:0] amo_addr, amo_wdata;
  wire        amo_gnt_r   = amo_req;
  wire [31:0] amo_rdata_r = ram[amo_addr[AW+1:2]];

  // ---- RVFI channel --------------------------------------------------------
  wire        rvfi_valid, rvfi_trap, rvfi_halt, rvfi_intr;
  wire [63:0] rvfi_order;
  wire [31:0] rvfi_insn;
  wire [1:0]  rvfi_mode, rvfi_ixl;
  wire [4:0]  rvfi_rs1_addr, rvfi_rs2_addr, rvfi_rd_addr;
  wire [31:0] rvfi_rs1_rdata, rvfi_rs2_rdata, rvfi_rd_wdata;
  wire [31:0] rvfi_pc_rdata, rvfi_pc_wdata;
  wire [31:0] rvfi_mem_addr, rvfi_mem_rdata, rvfi_mem_wdata;
  wire [3:0]  rvfi_mem_rmask, rvfi_mem_wmask;

  // ---- retire trace (unused here but part of the port list) ----------------
  wire        rv; wire [31:0] rpc, rins, rval; wire rwe; wire [4:0] rrd;

  mist_ep3_core #(.RESET_PC(32'h0)) u_core (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .dmem_gnt(1'b1),
    .bus_lock(), .snoop_we(1'b0), .snoop_addr(32'h0),
    .amo_req(amo_req), .amo_op(amo_op), .amo_addr(amo_addr),
    .amo_wdata(amo_wdata), .amo_rdata(amo_rdata_r), .amo_gnt(amo_gnt_r),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval),
    .rvfi_valid(rvfi_valid), .rvfi_order(rvfi_order), .rvfi_insn(rvfi_insn),
    .rvfi_trap(rvfi_trap), .rvfi_halt(rvfi_halt), .rvfi_intr(rvfi_intr),
    .rvfi_mode(rvfi_mode), .rvfi_ixl(rvfi_ixl),
    .rvfi_rs1_addr(rvfi_rs1_addr), .rvfi_rs2_addr(rvfi_rs2_addr),
    .rvfi_rs1_rdata(rvfi_rs1_rdata), .rvfi_rs2_rdata(rvfi_rs2_rdata),
    .rvfi_rd_addr(rvfi_rd_addr), .rvfi_rd_wdata(rvfi_rd_wdata),
    .rvfi_pc_rdata(rvfi_pc_rdata), .rvfi_pc_wdata(rvfi_pc_wdata),
    .rvfi_mem_addr(rvfi_mem_addr), .rvfi_mem_rmask(rvfi_mem_rmask),
    .rvfi_mem_wmask(rvfi_mem_wmask), .rvfi_mem_rdata(rvfi_mem_rdata),
    .rvfi_mem_wdata(rvfi_mem_wdata)
  );

  // ---- ordinary store write port (byte-enable merge) into the flat RAM -----
  logic        tohost_we; logic [31:0] tohost;
  always_ff @(posedge clk) begin
    tohost_we <= 1'b0;
    if (dmem_we) begin
      if (dmem_addr == TOHOST_ADDR) begin
        tohost    <= dmem_wdata;
        tohost_we <= 1'b1;
      end else begin
        if (dmem_be[0]) ram[dmem_idx][7:0]   <= dmem_wdata[7:0];
        if (dmem_be[1]) ram[dmem_idx][15:8]  <= dmem_wdata[15:8];
        if (dmem_be[2]) ram[dmem_idx][23:16] <= dmem_wdata[23:16];
        if (dmem_be[3]) ram[dmem_idx][31:24] <= dmem_wdata[31:24];
      end
    end
  end

  string  imem_file; integer i, errors = 0, checked = 0, stores = 0;
  // Negative control: +NEG=1 skips one order tick at checked==8 so checker (a)
  // MUST fire -> proves the RVFI order checker is load-bearing.
  integer neg = 0;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL no +IMEM"); $finish; end
    if ($value$plusargs("NEG=%d", neg)) $display("[RVFI] NEG mode = %0d", neg);
    for (i = 0; i < (1<<AW); i = i + 1) ram[i] = 32'h0000_0013; // NOP fill
    $display("[RVFI] Loading IMEM from: %s", imem_file);
    $readmemh(imem_file, ram);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  // ---- checker -------------------------------------------------------------
  logic [63:0] expect_order = 64'd0;
  logic [31:0] prev_pc_wdata; logic have_prev = 1'b0;

  // expected raw instruction currently in memory at rvfi_pc_rdata:
  //   compressed op -> low halfword zero-extended; else the 32-bit word (which
  //   for a straddling op is {word1[15:0], word0[31:16]}).
  function automatic [31:0] mem_insn(input [31:0] pc);
    logic [31:0] w0, w1;
    logic [15:0] half;
    begin
      w0   = ram[pc[AW+1:2]];
      w1   = ram[(pc+4)>>2];
      half = pc[1] ? w0[31:16] : w0[15:0];
      if (half[1:0] != 2'b11)            mem_insn = {16'b0, half};        // RVC
      else if (pc[1])                    mem_insn = {w1[15:0], w0[31:16]};// straddle
      else                               mem_insn = w0;                  // aligned
    end
  endfunction

  always @(posedge clk) begin
    if (!rst && rvfi_valid) begin
      checked = checked + 1;

      // (a) order contiguous
      if (neg != 0 && checked == 8) expect_order = expect_order + 64'd1; // neg-ctrl inject
      if (rvfi_order !== expect_order) begin
        $display("[RVFI] FAIL(a): order=%0d exp=%0d", rvfi_order, expect_order);
        errors = errors + 1;
      end
      expect_order = rvfi_order + 64'd1;

      // (b) x0 write carries zero
      if (rvfi_rd_addr == 5'd0 && rvfi_rd_wdata != 32'd0) begin
        $display("[RVFI] FAIL(b): x0 wdata=%08x != 0 (order %0d)", rvfi_rd_wdata, rvfi_order);
        errors = errors + 1;
      end

      // (c) PC continuity across sequential retirements
      if (have_prev && (rvfi_pc_rdata !== prev_pc_wdata)) begin
        $display("[RVFI] FAIL(c): pc_rdata=%08x != prev pc_wdata=%08x (order %0d)",
                 rvfi_pc_rdata, prev_pc_wdata, rvfi_order);
        errors = errors + 1;
      end
      prev_pc_wdata = rvfi_pc_wdata; have_prev = 1'b1;

      // insn never X
      if (^rvfi_insn === 1'bx) begin
        $display("[RVFI] FAIL: insn X at order %0d", rvfi_order); errors = errors + 1;
      end

      // (d) insn matches what memory holds at pc_rdata
      if (rvfi_insn !== mem_insn(rvfi_pc_rdata)) begin
        $display("[RVFI] FAIL(d): insn=%08x != mem@%08x=%08x (order %0d)",
                 rvfi_insn, rvfi_pc_rdata, mem_insn(rvfi_pc_rdata), rvfi_order);
        errors = errors + 1;
      end

      // (e) committed store: RAM word under the write mask must equal wdata
      if (rvfi_mem_wmask != 4'd0) begin
        logic [31:0] cur; logic ok;
        stores = stores + 1;
        cur = ram[rvfi_mem_addr[AW+1:2]];
        ok  = 1'b1;
        if (rvfi_mem_wmask[0] && (cur[7:0]   !== rvfi_mem_wdata[7:0]))   ok = 1'b0;
        if (rvfi_mem_wmask[1] && (cur[15:8]  !== rvfi_mem_wdata[15:8]))  ok = 1'b0;
        if (rvfi_mem_wmask[2] && (cur[23:16] !== rvfi_mem_wdata[23:16])) ok = 1'b0;
        if (rvfi_mem_wmask[3] && (cur[31:24] !== rvfi_mem_wdata[31:24])) ok = 1'b0;
        if (!ok) begin
          $display("[RVFI] FAIL(e): store@%08x mask=%b wdata=%08x but RAM=%08x (order %0d)",
                   rvfi_mem_addr, rvfi_mem_wmask, rvfi_mem_wdata, cur, rvfi_order);
          errors = errors + 1;
        end
      end
    end
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[RVFI] retires checked=%0d, stores checked=%0d, errors=%0d",
               checked, stores, errors);
      if (errors == 0 && tohost == 32'd1 && checked > 0) $display("RVFI: PASS");
      else $display("RVFI: FAIL");
      $finish;
    end
    if (cycle > 200000) begin $display("RVFI: FAIL (timeout)"); $finish; end
  end
endmodule
