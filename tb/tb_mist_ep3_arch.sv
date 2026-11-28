// ============================================================================
// tb_mist_ep3_arch.sv — RISC-V Architecture Test signature testbench for
// MIST-EP3 (hart 0 of mist_ep3_soc, NH=1).
//
//   sim/tb_mist_ep3_arch +IMEM=<hex> +SIGNATURE=<sig_out> \
//                        +SIG_BEGIN=0x... +SIG_END=0x...
//
// Memory conventions follow tb_mist_ep3_isa.sv: the SoC is instantiated
// unmodified with NH=1 (only hart 0 runs; the arch tests are single-threaded)
// and RESET_PC = DRAM_BASE (0x8000_0000). The same flat image is
// loaded into BOTH the instruction memory (fetch) and DRAM (loads/stores), since
// mist_ep3_soc only lets the data port write DRAM. The signature is therefore
// read back from DRAM. A store to tohost (0x2000_0000) ends the run.
// ============================================================================
`timescale 1ns/1ps

module tb_mist_ep3_arch;
  localparam int unsigned WORDS = 524288;         // 2 MB imem + 2 MB dram (jal-01 spans >1 MB)
  localparam logic [31:0] DRAM_BASE = 32'h8000_0000;

  logic clk = 1'b0;
  always #5 clk = ~clk;
  logic rst;

  logic [31:0] tohost;
  logic        tohost_we;
  logic        retire_valid;
  logic [31:0] retire_pc, retire_instr, retire_rd_val;
  logic        retire_rd_we;
  logic [4:0]  retire_rd;

  mist_ep3_soc #(
    .IMEM_WORDS(WORDS), .DRAM_WORDS(WORDS), .NH(1), .RESET_PC(DRAM_BASE)
  ) dut (
    .clk(clk), .rst(rst),
    .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(retire_valid), .retire_pc(retire_pc),
    .retire_instr(retire_instr), .retire_rd_we(retire_rd_we),
    .retire_rd(retire_rd), .retire_rd_val(retire_rd_val)
  );

  string  imem_file, sig_file;
  integer sig_begin = 0, sig_end = 0;
  integer sig_fd;
  integer i, cycle = 0;
  integer max_cycles = 20000000;
  integer trace_en = 0;

  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin
      $display("FATAL: no +IMEM=<file> given");
      $finish;
    end
    if ($value$plusargs("TRACE=%d", trace_en)) ;
    if ($value$plusargs("MAXCYCLES=%d", max_cycles)) ;
    for (i = 0; i < WORDS; i = i + 1) begin
      dut.imem[i] = 32'h0000_0013;   // NOP fill
      dut.dram[i] = 32'h0000_0000;
    end
    $readmemh(imem_file, dut.imem);
    $readmemh(imem_file, dut.dram);

    rst = 1'b1;
    repeat (4) @(posedge clk);
    rst = 1'b0;
  end

  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (!rst && trace_en && retire_valid)
      $display("[T] cyc=%0d pc=%08x instr=%08x", cycle, retire_pc, retire_instr);

    if (tohost_we) begin
      if ($value$plusargs("SIGNATURE=%s", sig_file) &&
          $value$plusargs("SIG_BEGIN=0x%x", sig_begin) &&
          $value$plusargs("SIG_END=0x%x", sig_end)) begin
        sig_fd = $fopen(sig_file, "w");
        if (sig_fd) begin
          for (integer a = sig_begin; a < sig_end; a = a + 4)
            $fdisplay(sig_fd, "%08x", dut.dram[(a - DRAM_BASE) >> 2]);
          $fclose(sig_fd);
        end else begin
          $display("ERROR: could not open signature file: %s", sig_file);
        end
      end
      if (tohost == 32'd1) $display("RESULT: PASS");
      else                 $display("RESULT: FAIL code=%0d", tohost);
      $finish;
    end

    if (cycle > max_cycles) begin
      $display("RESULT: FAIL timeout pc=%08x", retire_pc);
      $finish;
    end
  end
endmodule
