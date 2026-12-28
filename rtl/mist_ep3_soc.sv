// ============================================================================
// mist_ep3_soc.sv — small SoC for the tests of MIST-EP3: the harts, a program memory, a shared
// data memory and a mailbox.
//   0x0000_0000 program memory   0x1000_0000 +4 number of harts, +8 mailbox, +C mailbox full (bit 0)
//   0x2000_0000 tohost           0x8000_0000 data memory
// A write to the mailbox sets the flag, a read of the mailbox or a write to the flag clears it.
// ============================================================================
module mist_ep3_soc #(
  parameter int unsigned IMEM_WORDS = 8192,
  parameter int unsigned DRAM_WORDS = 8192,
  parameter int          NH         = 4,
  parameter logic [31:0] RESET_PC   = 32'h0
)(
  input  logic        clk, rst,
  output logic [31:0] tohost,
  output logic        tohost_we,
  // trace of hart 0
  output logic        retire_valid,
  output logic [31:0] retire_pc, retire_instr,
  output logic        retire_rd_we,
  output logic [4:0]  retire_rd,
  output logic [31:0] retire_rd_val
);
  logic [31:0] imem [0:IMEM_WORDS-1], dram [0:DRAM_WORDS-1];
  logic [31:0] ia [0:NH-1], id [0:NH-1], a, wd, rd;
  logic [NH-1:0] ien, hart, h_rv, h_rwe;
  logic re, we; logic [3:0] be;
  logic [31:0] h_pc [0:NH-1], h_ins [0:NH-1], h_val [0:NH-1]; logic [4:0] h_rd [0:NH-1];
  mist_ep3_core #(.NH(NH), .RESET_PC(RESET_PC)) u_core (
    .clk, .rst, .imem_addr(ia), .imem_en(ien), .imem_rdata(id), .dmem_addr(a), .dmem_wdata(wd), .dmem_re(re), .dmem_we(we), .dmem_be(be), .dmem_rdata(rd), .dmem_hart(hart),
    .irq_timer('0), .irq_soft('0), .irq_ext('0), .retire_valid(h_rv), .retire_rd_we(h_rwe), .retire_pc(h_pc), .retire_instr(h_ins), .retire_rd_val(h_val), .retire_rd(h_rd),
    .dbg_haltreq('0), .dbg_resumereq('0), .dbg_ar_valid('0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0), .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0), .dbg_halted(), .dbg_ar_done(), .dbg_ar_rdata());
  assign retire_valid = h_rv[0], retire_pc = h_pc[0], retire_instr = h_ins[0], retire_rd_we = h_rwe[0], retire_rd = h_rd[0], retire_rd_val = h_val[0];

  localparam int IW = $clog2(IMEM_WORDS), DW = $clog2(DRAM_WORDS);
  for (genvar h = 0; h < NH; h++) begin : g_ifetch
    always_ff @(posedge clk) if (ien[h]) id[h] <= imem[ia[h][IW+1:2]];
  end

  logic [31:0] mbox; logic mbox_full;
  wire in_dram = a[31] && a[30:DW+2] == '0, in_smp = a[31:16] == 16'h1000;
  always_ff @(posedge clk) begin
    tohost_we <= 1'b0;
    if (re) rd <= in_dram ? dram[a[DW+1:2]] : in_smp ? (a[3:2] == 2'd1 ? 32'(NH) : a[3:2] == 2'd2 ? mbox : a[3:2] == 2'd3 ? {31'd0, mbox_full} : 32'd0) : 32'd0;
    if (we && in_dram) for (int i = 0; i < 4; i++) if (be[i]) dram[a[DW+1:2]][8*i +: 8] <= wd[8*i +: 8];
    if (rst) begin mbox <= 32'd0; mbox_full <= 1'b0; end
    else if (in_smp) begin
      if (re && a[3:2] == 2'd2) mbox_full <= 1'b0;
      if (we && a[3:2] == 2'd2) begin mbox_full <= 1'b1; for (int i = 0; i < 4; i++) if (be[i]) mbox[8*i +: 8] <= wd[8*i +: 8]; end
      if (we && a[3:2] == 2'd3) mbox_full <= 1'b0;
    end
    if (we && !rst && a == 32'h2000_0000) begin tohost <= wd; tohost_we <= 1'b1; end
  end
endmodule
