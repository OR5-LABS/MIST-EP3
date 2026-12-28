// one_hart.sv - hart 0 of MIST-EP3 with the ports of a single core, for the architecture tests, Spike and the debug test.
// Hart 1 runs on the same memory port: BUSY = 1: LW and LR without a pause, so that hart 0 has to wait again and again; BUSY = 0: an
// empty loop.
module one_hart #(parameter logic [31:0] RESET_PC = 32'd0, parameter bit BUSY = 1'b1) (
  input  logic clk, rst,
  output logic [31:0] imem_addr, output logic imem_en, input logic [31:0] imem_rdata,
  output logic [31:0] dmem_addr, output logic dmem_re, dmem_we, output logic [3:0] dmem_be, output logic [31:0] dmem_wdata, input logic [31:0] dmem_rdata,
  input  logic irq_timer, irq_soft, irq_ext,
  output logic retire_valid, output logic [31:0] retire_pc, retire_instr, output logic retire_rd_we, output logic [4:0] retire_rd, output logic [31:0] retire_rd_val,
  input  logic dbg_haltreq, dbg_resumereq, output logic dbg_halted, input logic dbg_ar_valid, dbg_ar_write, dbg_ar_csr, input logic [11:0] dbg_ar_regno,
  input  logic [31:0] dbg_ar_wdata, output logic [31:0] dbg_ar_rdata, output logic dbg_ar_done
);
  logic [31:0] ia [0:1], id [0:1], pc [0:1], ins [0:1], val [0:1], ard [0:1], a; logic [4:0] rd [0:1]; logic [1:0] ien, hart, rv, rwe, hd, dn; logic re;
  mist_ep3_core #(.NH(2), .RESET_PC(RESET_PC)) u (.clk, .rst, .imem_addr(ia), .imem_en(ien), .imem_rdata(id),
    .dmem_addr(a), .dmem_wdata, .dmem_re(re), .dmem_we, .dmem_be, .dmem_rdata, .dmem_hart(hart),
    .irq_timer({1'b0, irq_timer}), .irq_soft({1'b0, irq_soft}), .irq_ext({1'b0, irq_ext}),
    .retire_valid(rv), .retire_rd_we(rwe), .retire_pc(pc), .retire_instr(ins), .retire_rd_val(val), .retire_rd(rd),
    .dbg_haltreq({1'b0, dbg_haltreq}), .dbg_resumereq({1'b0, dbg_resumereq}), .dbg_ar_valid({1'b0, dbg_ar_valid}), .dbg_ar_write, .dbg_ar_csr, .dbg_ar_regno, .dbg_ar_wdata,
    .dbg_halted(hd), .dbg_ar_done(dn), .dbg_ar_rdata(ard));
  assign imem_addr = ia[0], imem_en = ien[0], id[0] = imem_rdata, dmem_addr = a, dmem_re = re && hart[0];      // the loads of hart 1 go nowhere
  assign retire_valid = rv[0], retire_rd_we = rwe[0], retire_pc = pc[0], retire_instr = ins[0], retire_rd_val = val[0], retire_rd = rd[0];
  assign dbg_halted = hd[0], dbg_ar_done = dn[0], dbg_ar_rdata = ard[0];
  // hart 1: lw x5, 0(x0) and lr.w x5, (x0) in random order without a pause; LR owns the memory for some cycles
  logic [15:0] r; always_ff @(posedge clk) r <= rst ? 16'hACE1 : {r[14:0], r[15] ^ r[13] ^ r[12] ^ r[10]};
  always_ff @(posedge clk) if (ien[1]) id[1] <= !BUSY ? 32'h0000_006F : r[0] ? 32'h0000_2283 : 32'h1000_22AF;
endmodule
