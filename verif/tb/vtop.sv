// Verification top: One hart of MIST-EP3 with its memory ports, interrupts and RVFI trace exposed.
// The memory and devices are modelled in vtop.cpp.
module vtop #(
  parameter logic [31:0] RESET_PC = 32'h8000_0000
)(
  input  wire        clk, rst,
  output wire [31:0] imem_addr, input wire [31:0] imem_rdata,
  output wire [31:0] dmem_addr, output wire dmem_re, dmem_we, output wire [3:0] dmem_be,
  output wire [31:0] dmem_wdata, input wire [31:0] dmem_rdata,
  input  wire        irq_timer, irq_soft, irq_ext,
  output wire        rvfi_valid, rvfi_trap, rvfi_intr,
  output wire [31:0] rvfi_insn, rvfi_pc_rdata, rvfi_pc_wdata, rvfi_rd_wdata,
  output wire [4:0]  rvfi_rd_addr, output wire [1:0] rvfi_mode,
  output wire [31:0] rvfi_mem_addr, rvfi_mem_wdata, rvfi_mem_rdata,
  output wire [3:0]  rvfi_mem_rmask, rvfi_mem_wmask
);
  // the bus is granted after a random number of cycles; read data is valid only with the grant
  logic [15:0] lfsr; wire gnt = lfsr[0] | lfsr[3]; wire re, we;
  always_ff @(posedge clk) lfsr <= rst ? 16'hACE1 : {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
  assign dmem_re = re && gnt, dmem_we = we && gnt;
  mist_ep3_core #(.RESET_PC(RESET_PC)) u_core (
    .clk, .rst, .imem_addr, .imem_rdata, .dmem_addr, .dmem_re(re), .dmem_we(we), .dmem_be, .dmem_wdata, .dmem_rdata,
    .dmem_gnt(gnt && (re || we)), .bus_lock(), .snoop_we(1'b0), .snoop_addr(32'd0),
    .amo_req(), .amo_op(), .amo_addr(), .amo_wdata(), .amo_rdata(32'd0), .amo_gnt(1'b1),
    .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val(),
    .rvfi_valid, .rvfi_order(), .rvfi_insn, .rvfi_trap, .rvfi_halt(), .rvfi_intr, .rvfi_mode, .rvfi_ixl(),
    .rvfi_rs1_addr(), .rvfi_rs2_addr(), .rvfi_rs1_rdata(), .rvfi_rs2_rdata(), .rvfi_rd_addr, .rvfi_rd_wdata,
    .rvfi_pc_rdata, .rvfi_pc_wdata, .rvfi_mem_addr, .rvfi_mem_rmask, .rvfi_mem_wmask, .rvfi_mem_rdata, .rvfi_mem_wdata);
endmodule
