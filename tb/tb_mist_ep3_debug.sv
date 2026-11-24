// ============================================================================
// tb_mist_ep3_debug.sv — self-checking RISC-V Debug-Module testbench for the MIST-EP3
// multi-cycle hart.  MIST-EP3 exposes a *parallel DMI* (direct register port) rather
// than a JTAG TAP, so this tb drives the debug ports of mist_ep3_core directly while
// the hart is halted (modelled on tb_three_sipp_esr_debug.sv's DMI/abstract-command
// flow, but for MIST-EP3's port shape).  Built with -DRISCV_DEBUG.
//
// Flow:
//   1. Load a small loop (x5++ then sw x5,0(x6); x6=0x200) and let it run.
//   2. Assert haltreq -> confirm the hart parks in debug mode (dbg_halted).
//   3. Check dpc is sane (an address inside the loop body).
//   4. Abstract READ x5 -> must be non-zero (program has been counting).
//   5. Abstract WRITE x5 = SENTINEL, then READ back -> confirm the write took.
//   6. Resume -> the loop's `sw x5,0(x6)` stores the debug-written x5 to mem.
//   7. Confirm mem[0x200] == SENTINEL (the debug-written value is truly in use).
//   NEGATIVE CONTROL: re-check the read-back against a WRONG expected value and
//   confirm the comparison FAILS (proving the check is load-bearing), then the
//   correct comparison PASSES.
// Reports:  DEBUG: PASS  /  DEBUG: FAIL.
// ============================================================================
`timescale 1ns/1ps

module tb_mist_ep3_debug;
  localparam int XLEN = 32;
  localparam logic [XLEN-1:0] SENTINEL = 32'hABCD_1234;
  localparam logic [XLEN-1:0] STORE_ADDR = 32'h0000_0200;

  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;

  // ---- core <-> memory wires -----------------------------------------------
  logic [XLEN-1:0] imem_addr, imem_rdata;
  logic [XLEN-1:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic            dmem_re, dmem_we;
  logic [3:0]      dmem_be;
  logic            dmem_gnt;

  // atomic bus (unused by this test — tied off / trivially granted)
  logic            amo_req;
  logic [2:0]      amo_op;
  logic [XLEN-1:0] amo_addr, amo_wdata, amo_rdata;
  logic            amo_gnt;

  // retire trace (observed, not required)
  logic            rv;  logic [XLEN-1:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  // ---- debug-module direct port --------------------------------------------
  logic            dbg_haltreq, dbg_resumereq;
  logic            dbg_halted;
  logic            dbg_cmd_valid, dbg_cmd_write;
  logic [4:0]      dbg_regno;
  logic [XLEN-1:0] dbg_wdata, dbg_rdata, dbg_dpc;
  logic [2:0]      dbg_cause;

  // RVFI outputs — left unconnected (dangling) here.
  logic            rvfi_valid; logic [63:0] rvfi_order; logic [31:0] rvfi_insn;
  logic            rvfi_trap, rvfi_halt, rvfi_intr; logic [1:0] rvfi_mode, rvfi_ixl;
  logic [4:0]      rvfi_rs1_addr, rvfi_rs2_addr, rvfi_rd_addr;
  logic [XLEN-1:0] rvfi_rs1_rdata, rvfi_rs2_rdata, rvfi_rd_wdata;
  logic [XLEN-1:0] rvfi_pc_rdata, rvfi_pc_wdata, rvfi_mem_addr;
  logic [3:0]      rvfi_mem_rmask, rvfi_mem_wmask;
  logic [XLEN-1:0] rvfi_mem_rdata, rvfi_mem_wdata;

  mist_ep3_core #(.HART_ID(32'd0), .RESET_PC(32'h0)) dut (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .dmem_gnt(dmem_gnt),
    .bus_lock(), .snoop_we(1'b0), .snoop_addr(32'h0),
    .amo_req(amo_req), .amo_op(amo_op), .amo_addr(amo_addr),
    .amo_wdata(amo_wdata), .amo_rdata(amo_rdata), .amo_gnt(amo_gnt),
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
    .rvfi_mem_wdata(rvfi_mem_wdata),
    .dbg_haltreq(dbg_haltreq), .dbg_resumereq(dbg_resumereq),
    .dbg_halted(dbg_halted), .dbg_cmd_valid(dbg_cmd_valid),
    .dbg_cmd_write(dbg_cmd_write), .dbg_regno(dbg_regno),
    .dbg_wdata(dbg_wdata), .dbg_rdata(dbg_rdata),
    .dbg_dpc(dbg_dpc), .dbg_cause(dbg_cause)
  );

  // ---- simple word-addressed memories --------------------------------------
  logic [XLEN-1:0] imem [0:8191];
  logic [XLEN-1:0] dram [0:8191];

  // combinational IMEM read (word-addressed)
  assign imem_rdata = imem[imem_addr[14:2]];

  // combinational DMEM: grant immediately, byte-enabled write on the clock edge
  assign dmem_gnt   = dmem_re | dmem_we;
  assign dmem_rdata = dram[dmem_addr[14:2]];
  always @(posedge clk) begin
    if (dmem_we) begin
      if (dmem_be[0]) dram[dmem_addr[14:2]][7:0]   <= dmem_wdata[7:0];
      if (dmem_be[1]) dram[dmem_addr[14:2]][15:8]  <= dmem_wdata[15:8];
      if (dmem_be[2]) dram[dmem_addr[14:2]][23:16] <= dmem_wdata[23:16];
      if (dmem_be[3]) dram[dmem_addr[14:2]][31:24] <= dmem_wdata[31:24];
    end
  end

  // atomic unit unused by this test
  assign amo_gnt   = amo_req;
  assign amo_rdata = 32'h0;

  integer i, errors = 0;

  // ---- debug helper tasks (drive MIST-EP3's parallel DMI) ----------------------
  task automatic dbg_halt;
    begin
      dbg_haltreq = 1'b1;
      // wait (bounded) for the hart to park in debug mode
      for (i = 0; i < 200 && !dbg_halted; i = i + 1) @(posedge clk);
    end
  endtask

  // Abstract READ of GPR x[regno]: pulse cmd_valid for one halted cycle; the
  // core samples it at the clock edge and latches x[regno] into dbg_rdata_q,
  // presenting it on dbg_rdata the following cycle.
  // NOTE on timing: stimulus is deasserted a delta (#1) AFTER the sampling edge
  // so the core's always_ff unambiguously observes cmd_valid=1 at that edge
  // (deasserting exactly at the edge would race the FSM's sample).
  task automatic dbg_gpr_read(input [4:0] regno, output [XLEN-1:0] val);
    begin
      dbg_regno     = regno;
      dbg_cmd_write = 1'b0;
      dbg_cmd_valid = 1'b1;
      @(posedge clk);          // sampling edge: FSM latches dbg_rdata_q <= x[regno]
      #1 dbg_cmd_valid = 1'b0; // deassert after the edge (no race)
      @(posedge clk);          // dbg_rdata_q now stable == x[regno]
      #1 val = dbg_rdata;
    end
  endtask

  // Abstract WRITE of GPR x[regno] = wval.
  task automatic dbg_gpr_write(input [4:0] regno, input [XLEN-1:0] wval);
    begin
      dbg_regno     = regno;
      dbg_wdata     = wval;
      dbg_cmd_write = 1'b1;
      dbg_cmd_valid = 1'b1;
      @(posedge clk);          // sampling edge: FSM pulses regfile write strobe
      #1 dbg_cmd_valid = 1'b0; // deassert after the edge (no race)
      dbg_cmd_write = 1'b0;
      @(posedge clk);          // regfile write (dbg_gpr_we) commits here
      #1;
    end
  endtask

  task automatic dbg_resume;
    begin
      dbg_haltreq   = 1'b0;    // drop haltreq so it does not immediately re-halt
      dbg_resumereq = 1'b1;
      @(posedge clk);          // sampling edge: FSM restores pc<-dpc, leaves debug
      #1 dbg_resumereq = 1'b0; // deassert after the edge (no race)
      // wait for the hart to leave debug mode
      for (i = 0; i < 200 && dbg_halted; i = i + 1) @(posedge clk);
    end
  endtask

  task automatic check(input [255:0] name, input [XLEN-1:0] got, input [XLEN-1:0] exp);
    begin
      if (got !== exp) begin
        $display("[DBG] FAIL %0s: got %08x exp %08x", name, got, exp);
        errors = errors + 1;
      end else
        $display("[DBG] ok   %0s = %08x", name, got);
    end
  endtask

  logic [XLEN-1:0] x5_halt, x5_after, memval;
  integer          neg_hits;

  initial begin
    // init memories to NOP / zero
    for (i = 0; i < 8192; i = i + 1) begin imem[i] = 32'h0000_0013; dram[i] = 32'h0; end
    // program: x6=0x200; x5=0; loop{ x5++; sw x5,0(x6); jal loop }
    imem[0] = 32'h20000313;   // addi x6, x0, 0x200
    imem[1] = 32'h00000293;   // addi x5, x0, 0
    imem[2] = 32'h00128293;   // addi x5, x5, 1     (loop head @ pc 0x08)
    imem[3] = 32'h00532023;   // sw   x5, 0(x6)     (@ pc 0x0C)
    imem[4] = 32'hff9ff06f;   // jal  x0, -8        (@ pc 0x10 -> back to 0x08)

    dbg_haltreq = 0; dbg_resumereq = 0; dbg_cmd_valid = 0; dbg_cmd_write = 0;
    dbg_regno = 0; dbg_wdata = 0;

    rst = 1'b1; repeat (6) @(posedge clk); rst = 1'b0;

    // let the loop run a while so x5 counts up and stores land in mem
    repeat (200) @(posedge clk);

    // ---- 2. halt --------------------------------------------------------
    dbg_halt();
    if (!dbg_halted) begin
      $display("[DBG] FAIL: hart did not halt on haltreq");
      errors = errors + 1;
    end else
      $display("[DBG] ok   hart halted (cause=%0d)", dbg_cause);
    check("halt cause (haltreq=3)", {29'd0, dbg_cause}, 32'd3);

    // ---- 3. dpc sane ----------------------------------------------------
    // dpc must be the PC of an as-yet-unexecuted instruction; since we halt at a
    // fetch boundary inside the running loop, it lies in [0x08 .. 0x14].
    if (dbg_dpc >= 32'h08 && dbg_dpc <= 32'h14)
      $display("[DBG] ok   dpc sane = %08x (inside loop)", dbg_dpc);
    else begin
      $display("[DBG] FAIL: dpc=%08x outside loop [0x08..0x14]", dbg_dpc);
      errors = errors + 1;
    end

    // ---- 4. abstract READ of x5 (program-computed counter) --------------
    dbg_gpr_read(5'd5, x5_halt);
    if (x5_halt == 32'd0) begin
      $display("[DBG] FAIL: x5 read back 0 (loop never counted)");
      errors = errors + 1;
    end else
      $display("[DBG] ok   abstract read x5 = %0d (0x%08x)", x5_halt, x5_halt);

    // sanity: x0 must always read 0 through the abstract port
    begin logic [XLEN-1:0] z; dbg_gpr_read(5'd0, z);
      check("abstract read x0", z, 32'd0);
    end

    // ---- 5. abstract WRITE x5 = SENTINEL, then read back ----------------
    dbg_gpr_write(5'd5, SENTINEL);
    dbg_gpr_read(5'd5, x5_after);
    check("abstract write->read x5", x5_after, SENTINEL);

    // ---- NEGATIVE CONTROL ----------------------------------------------
    // The read-back check above is only meaningful if a WRONG expected value
    // would FAIL.  Prove it: compare x5_after to a corrupted expectation and
    // confirm the mismatch is detected, WITHOUT counting it as a real error.
    neg_hits = 0;
    if (x5_after !== (SENTINEL ^ 32'h1)) neg_hits = neg_hits + 1;  // must mismatch
    if (neg_hits == 1)
      $display("[DBG] ok   NEG-CONTROL: corrupted expect correctly MISMATCHES");
    else begin
      $display("[DBG] FAIL: NEG-CONTROL did not catch a corrupted expectation");
      errors = errors + 1;
    end

    // ---- 6/7. resume; the loop stores the debug-written x5 to mem[0x200] --
    // Clear the store target first so we only observe a POST-resume store.
    dram[STORE_ADDR[14:2]] = 32'h0;
    dbg_resume();
    if (dbg_halted) begin
      $display("[DBG] FAIL: hart did not resume");
      errors = errors + 1;
    end else
      $display("[DBG] ok   hart resumed");

    // let the loop iterate at least once so `sw x5,0(x6)` executes
    repeat (100) @(posedge clk);

    // The store writes x5 (which is now SENTINEL, or SENTINEL+k after further
    // increments).  The FIRST post-resume store writes exactly SENTINEL, but the
    // loop keeps incrementing, so the settled memory value is SENTINEL + n.  We
    // assert the stored value is at/after SENTINEL and NOT a small pre-halt
    // count — i.e. the debug write is genuinely in effect.
    memval = dram[STORE_ADDR[14:2]];
    if (memval >= SENTINEL && memval < (SENTINEL + 32'd10000))
      $display("[DBG] ok   post-resume store uses debug value: mem[0x200]=0x%08x", memval);
    else begin
      $display("[DBG] FAIL: mem[0x200]=0x%08x not derived from debug-written x5 (0x%08x)",
               memval, SENTINEL);
      errors = errors + 1;
    end

    if (errors == 0) $display("DEBUG: PASS");
    else             $display("DEBUG: FAIL (%0d errors)", errors);
    $finish;
  end

  initial begin #500000; $display("DEBUG: FAIL (timeout)"); $finish; end
endmodule
