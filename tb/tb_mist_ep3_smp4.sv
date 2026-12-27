// tb_mist_ep3_smp4.sv — 4-hart LR/SC atomic-increment stress for the MIST-EP3 SMP node.
//   vvp sim/tb_mist_ep3_smp4 +IMEM=programs/build/mist_ep3_smp4.hex
// All 4 harts LR/SC-increment one shared counter ITERS times each; hart 0 then
// verifies the grand total == 4*ITERS and writes tohost (1=PASS, else FAIL).
`timescale 1ns/1ps
module tb_mist_ep3_smp4;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  // 4-hart instance — this is the deepening under test.
  mist_ep3_soc #(.NH(4)) dut(
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval),
    .fault_valid(fv), .fault_cause(fc), .fault_pc(fp)
  );

  // +FAULTS prints every fault that a hart reports
  wire [3:0] fv; wire [3:0] fc [4]; wire [31:0] fp [4]; bit show = 1'b0;
  initial show = $test$plusargs("FAULTS");
  always @(posedge clk) if (!rst && show) for (int h = 0; h < 4; h++) if (fv[h]) $display("[FAULT] hart %0d cause %0d pc %08x", h, fc[h], fp[h]);

  string imem_file; integer i;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL: no +IMEM"); $finish; end
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 32'h0; end
    $display("[TB] Loading IMEM from: %s", imem_file);
    $readmemh(imem_file, dut.imem);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
    $display("[TB] Reset released (NH=4)");
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[TB] tohost = 0x%08x at cycle %0d", tohost, cycle);
      // report the final shared counter (word at 0x80000300 -> dram index 0xC0)
      $display("[TB] final counter (0x80000300) = %0d (0x%08x)",
               dut.dram[32'h300>>2], dut.dram[32'h300>>2]);
      $display("[TB] final done    (0x80000310) = %0d",
               dut.dram[32'h310>>2]);
      if (tohost == 32'd1) $display("[TB] PASS"); else $display("[TB] FAIL (code %0d)", tohost);
      $finish;
    end
    if (cycle > 200000) begin $display("[TB] TIMEOUT"); $finish; end
  end
endmodule
