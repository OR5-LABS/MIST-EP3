// Verification top: hart 0 of MIST-EP3 (hart 1 loads at the same time) with its memory ports, interrupts and RVFI trace exposed.
// The memory and devices are modelled in vtop.cpp.
module vtop #(
  parameter logic [31:0] RESET_PC = 32'h8000_0000
)(
  input  wire        clk, rst,
  output wire [31:0] imem_addr, output wire imem_en, input wire [31:0] imem_rdata,
  output wire [31:0] dmem_addr, output wire dmem_re, dmem_we, output wire [3:0] dmem_be,
  output wire [31:0] dmem_wdata, input wire [31:0] dmem_rdata,
  input  wire        irq_timer, irq_soft, irq_ext,
  output wire        rvfi_valid, rvfi_trap, rvfi_intr,
  output wire [31:0] rvfi_insn, rvfi_pc_rdata, rvfi_pc_wdata, rvfi_rd_wdata,
  output wire [4:0]  rvfi_rd_addr, output wire [1:0] rvfi_mode,
  output wire [31:0] rvfi_mem_addr, rvfi_mem_wdata, rvfi_mem_rdata,
  output wire [3:0]  rvfi_mem_rmask, rvfi_mem_wmask
);
  one_hart #(.RESET_PC(RESET_PC)) u_core (
    .clk, .rst, .imem_addr, .imem_en, .imem_rdata, .dmem_addr, .dmem_re, .dmem_we, .dmem_be, .dmem_wdata, .dmem_rdata, .irq_timer, .irq_soft, .irq_ext,
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(), .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done(),
    .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val());
  assign rvfi_valid = u_core.u.g_hart[0].u_hart.rvfi_valid;
  assign rvfi_trap = u_core.u.g_hart[0].u_hart.rvfi_trap;
  assign rvfi_intr = u_core.u.g_hart[0].u_hart.rvfi_intr;
  assign rvfi_insn = u_core.u.g_hart[0].u_hart.rvfi_insn;
  assign rvfi_pc_rdata = u_core.u.g_hart[0].u_hart.rvfi_pc_rdata;
  assign rvfi_pc_wdata = u_core.u.g_hart[0].u_hart.rvfi_pc_wdata;
  assign rvfi_rd_wdata = u_core.u.g_hart[0].u_hart.rvfi_rd_wdata;
  assign rvfi_rd_addr = u_core.u.g_hart[0].u_hart.rvfi_rd_addr;
  assign rvfi_mode = u_core.u.g_hart[0].u_hart.rvfi_mode;
  assign rvfi_mem_addr = u_core.u.g_hart[0].u_hart.rvfi_mem_addr;
  assign rvfi_mem_wdata = u_core.u.g_hart[0].u_hart.rvfi_mem_wdata;
  assign rvfi_mem_rdata = u_core.u.g_hart[0].u_hart.rvfi_mem_rdata;
  assign rvfi_mem_rmask = u_core.u.g_hart[0].u_hart.rvfi_mem_rmask;
  assign rvfi_mem_wmask = u_core.u.g_hart[0].u_hart.rvfi_mem_wmask;
endmodule
