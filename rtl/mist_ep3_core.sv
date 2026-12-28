// ============================================================================
// mist_ep3_core.sv — MIST-EP3: NH harts (RV32IMAC, the MIST-ES core with SMP = 1) on one
// data memory port, with atomics that no other hart can interrupt.
//
// Memories are synchronous: a cycle with imem_en[h] or dmem_re = 1 presents an address, the
// data is used in the next cycle; dmem_we writes at the end of its cycle. The instruction memory
// must hold its output until the next imem_en[h], as block RAM does. The data memory takes one
// access in every cycle. Hart h reads h from mhartid, or with MHART.
// ============================================================================
module mist_ep3_core #(
  parameter int          NH       = 4,             // number of harts, 2 to 4
  parameter logic [31:0] RESET_PC = 32'h0000_0000
)(
  input  logic          clk, rst,
  // instruction memory: one read port for each hart
  output logic [31:0]   imem_addr [0:NH-1],
  output logic [NH-1:0] imem_en,
  input  logic [31:0]   imem_rdata [0:NH-1],
  // data memory, shared
  output logic [31:0]   dmem_addr, dmem_wdata,
  output logic          dmem_re, dmem_we,
  output logic [3:0]    dmem_be,
  input  logic [31:0]   dmem_rdata,
  output logic [NH-1:0] dmem_hart,                 // the hart of this access, one bit
  input  logic [NH-1:0] irq_timer, irq_soft, irq_ext,       // tie 0 if unused
  output logic [NH-1:0] retire_valid, retire_rd_we,
  output logic [31:0]   retire_pc [0:NH-1], retire_instr [0:NH-1], retire_rd_val [0:NH-1],
  output logic [4:0]    retire_rd [0:NH-1],
  // debug port of each hart: see mist_es_core.sv (tie the inputs to 0 without a debug module)
  input  logic [NH-1:0] dbg_haltreq, dbg_resumereq, dbg_ar_valid,
  input  logic          dbg_ar_write, dbg_ar_csr,
  input  logic [11:0]   dbg_ar_regno,
  input  logic [31:0]   dbg_ar_wdata,
  output logic [NH-1:0] dbg_halted, dbg_ar_done,
  output logic [31:0]   dbg_ar_rdata [0:NH-1]
);
  logic [NH-1:0] re, we, lck, own, stall;
  logic [31:0]   addr [0:NH-1], wdata [0:NH-1];
  logic [3:0]    be [0:NH-1];

  for (genvar h = 0; h < NH; h++) begin : g_hart
    mist_es_core #(.RESET_PC(RESET_PC), .SECURE(1'b0), .ATOMIC(1'b1), .VEC(1'b0), .SMP(1'b1), .HART_ID(h)) u_hart (
      .clk, .rst, .imem_addr(imem_addr[h]), .imem_en(imem_en[h]), .imem_rdata(imem_rdata[h]),
      .dmem_addr(addr[h]), .dmem_re(re[h]), .dmem_we(we[h]), .dmem_be(be[h]), .dmem_wdata(wdata[h]), .dmem_rdata(dmem_rdata),
      .irq_timer(irq_timer[h]), .irq_soft(irq_soft[h]), .irq_ext(irq_ext[h]), .mem_stall(stall[h]),
      .bus_lock(lck[h]), .bus_own(own[h]), .snoop_we(dmem_we && !dmem_hart[h]), .snoop_addr(dmem_addr[31:2]),
      .retire_valid(retire_valid[h]), .retire_pc(retire_pc[h]), .retire_instr(retire_instr[h]), .retire_rd_we(retire_rd_we[h]),
      .retire_rd(retire_rd[h]), .retire_rd_val(retire_rd_val[h]), .wr_we(), .wr_rd(), .wr_val(),
      .dbg_haltreq(dbg_haltreq[h]), .dbg_resumereq(dbg_resumereq[h]), .dbg_halted(dbg_halted[h]), .dbg_ar_valid(dbg_ar_valid[h]),
      .dbg_ar_write, .dbg_ar_csr, .dbg_ar_regno, .dbg_ar_wdata, .dbg_ar_rdata(dbg_ar_rdata[h]), .dbg_ar_done(dbg_ar_done[h]),
      .vec_active(), .vec_instr(), .vec_rs1(), .vec_rs2(), .vec_vs_off(), .vec_done(1'b0), .vec_trap(1'b0), .vec_cause(4'd0),
      .vec_rd_we(1'b0), .vec_rd_val(32'd0), .vec_dirty(1'b0), .vec_addr(32'd0), .vec_re(1'b0), .vec_we(1'b0), .vec_wdata(32'd0));
  end

  mist_ep3_bus #(.NH(NH)) u_bus (
    .clk, .rst, .h_re(re), .h_we(we), .h_lock(lck), .h_addr(addr), .h_wdata(wdata), .h_be(be), .h_stall(stall), .h_own(own),
    .m_re(dmem_re), .m_we(dmem_we), .m_addr(dmem_addr), .m_wdata(dmem_wdata), .m_be(dmem_be), .m_gnt(dmem_hart));
endmodule
