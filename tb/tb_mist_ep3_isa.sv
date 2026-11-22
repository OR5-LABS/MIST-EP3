// ============================================================================
// tb_mist_ep3_isa.sv — run one official riscv-tests image on the MIST-EP3 SoC.
//
//   vvp sim/tb_mist_ep3_isa +HEX=build/isa/add.hex [+TIMEOUT=<cycles>]
//
// The SoC is instantiated with a single hart (NH=1): the official ISA tests are
// single-threaded programs that would otherwise be executed by all harts at
// once and corrupt each other's data.  Multi-hart behaviour is covered by
// build.sh (2 harts) and build_smp4.sh (4 harts).
//
// The test image is linked contiguously at 0x8000_0000 (isa/link.ld) and loaded
// into BOTH memories of the SoC: the read-only fetch IMEM (which aliases the
// low address bits) and the shared DRAM at 0x8000_0000.  Code therefore
// executes from IMEM while loads/stores hit the DRAM copy at the same address.
//
// Verdict: the test writes tohost (0x2000_0000).  1 => RESULT: PASS,
// anything else => RESULT: FAIL (testnum n), and running out of cycles =>
// RESULT: TIMEOUT.  Exactly one RESULT line is printed.
// ============================================================================
`timescale 1ns/1ps
module tb_mist_ep3_isa;
  localparam int MEM_WORDS = 8192;            // 32 KB IMEM and 32 KB DRAM

  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  mist_ep3_soc #(
    .IMEM_WORDS(MEM_WORDS), .DRAM_WORDS(MEM_WORDS),
    .NH(1), .RESET_PC(32'h8000_0000)
  ) dut (
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval)
  );

  string  hexf;
  integer i;
  integer timeout = 2000000;

  initial begin
    if (!$value$plusargs("HEX=%s", hexf)) begin
      $display("RESULT: FAIL (no +HEX given)"); $finish;
    end
    void'($value$plusargs("TIMEOUT=%d", timeout));
    for (i = 0; i < MEM_WORDS; i = i + 1) begin
      dut.imem[i] = 32'h0000_0000;
      dut.dram[i] = 32'h0000_0000;
    end
    // same image in both memories: IMEM is fetched from, DRAM is loaded/stored
    $readmemh(hexf, dut.imem);
    $readmemh(hexf, dut.dram);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  integer cycle = 0;
  integer do_trace = 0;
  initial void'($value$plusargs("TRACE=%d", do_trace));

  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (do_trace && rv)
      $display("[T] cyc=%0d pc=%08x instr=%08x", cycle, rpc, rins);
    if (tohost_we) begin
      if (tohost == 32'd1) $display("RESULT: PASS");
      else                 $display("RESULT: FAIL (testnum %0d, tohost 0x%08x)",
                                    tohost >> 1, tohost);
      $finish;
    end
    if (cycle > timeout) begin
      $display("RESULT: TIMEOUT (%0d cycles, pc=%08x)", cycle, rpc);
      $finish;
    end
  end
endmodule
