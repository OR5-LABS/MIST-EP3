// Hart 0 of MIST-EP3 with synchronous memories; hart 1 uses the same memory port (STALL = 1: all the time). The outputs are registered: they describe the
// instruction that finished in the previous cycle, and the state before it.
module dut #(parameter bit SECURE = 0, STALL = 0) (
  input wire clk, rst, input wire [2:0] irq,      // external, software, timer
  output logic rv, output logic [31:0] rpc, rin, output logic rwe, output logic [4:0] rrd, output logic [31:0] rval,
  output logic rtrap, rirq, output logic [2:0] rmip, rimip, rhigh,   // it trapped; an interrupt was taken before it; lines: seen by it, at the interrupt, high all the time
  output logic wv, output logic [31:0] wa, wd, output logic [3:0] wb,
  output logic [1:0] c_prv, output logic [31:0] c_mstatus, c_mie, c_mtvec, c_mscratch, c_mepc, c_mcause, c_mtval,
  output logic [2:0] c_mseccfg, output logic [63:0] c_pmpcfg, output logic [31:0] c_pmpaddr [0:7], output logic [31:0] c_waits, output logic rscw);      // cycles in which hart 0 waited for the other hart
  wire [31:0] ia, da, dw; wire ien, dre, dwe; wire [3:0] dbe; wire cv, cwe; wire [31:0] cpc, cin, cval; wire [4:0] crd;
  // mem is written with the delay of the reports (below), memc is the memory of the core
  logic [31:0] mem [0:65535] /*verilator public_flat_rw*/, memc [0:65535] /*verilator public_flat_rw*/;
  logic [31:0] ir, dr;
  always_ff @(posedge clk) begin if (ien) ir <= memc[ia[17:2]]; dr <= dre ? memc[da[17:2]] : 32'hDEAD_BEEF; end
  wire trap = c.u.g_hart[0].u_hart.trap, ev = !rst && cv;
  // A store reaches the memory after its instruction has finished, up to a few cycles later. So the report of the instruction
  // leaves the bench D cycles after the one of the write.
  localparam int D = 6;
  logic x_scw;                         // the instruction is an SC that writes
  localparam int B = 1 + 1 + 32 + 32 + 1 + 5 + 32 + 1 + 1 + 3 + 3 + 3 + 2 + 7*32;
  logic [B-1:0] q [0:D-1];
  logic x_rv, x_rwe, x_rtrap, x_rirq, x_wv; logic [31:0] x_rpc, x_rin, x_rval, x_wa, x_wd; logic [4:0] x_rrd; logic [2:0] x_rmip, x_rimip, x_rhigh; logic [3:0] x_wb;
  logic [1:0] x_prv; logic [31:0] x_mstatus, x_mie, x_mtvec, x_mscratch, x_mepc, x_mcause, x_mtval;
  always_ff @(posedge clk) begin
    {wv, wa, wd, wb} <= rst ? '0 : {x_wv, x_wa, x_wd, x_wb};
    if (x_wv) for (int i = 0; i < 4; i++) if (x_wb[i]) mem[x_wa[17:2]][8*i +: 8] <= x_wd[8*i +: 8];
    q[0] <= rst ? '0 : {x_scw, x_rv, x_rpc, x_rin, x_rwe, x_rrd, x_rval, x_rtrap, x_rirq, x_rmip, x_rimip, x_rhigh, x_prv, x_mstatus, x_mie, x_mtvec, x_mscratch, x_mepc, x_mcause, x_mtval};
    for (int i = 1; i < D; i++) q[i] <= rst ? '0 : q[i-1];
    {rscw, rv, rpc, rin, rwe, rrd, rval, rtrap, rirq, rmip, rimip, rhigh, c_prv, c_mstatus, c_mie, c_mtvec, c_mscratch, c_mepc, c_mcause, c_mtval} <= rst ? '0 : q[D-1];
  end
  always_ff @(posedge clk) c_waits <= rst ? 32'd0 : c_waits + 32'(c.u.u_bus.v[0] && !c.u.u_bus.m_gnt[0]);
  assign c_mseccfg = 3'd0; assign c_pmpcfg = 64'd0; for (genvar i = 0; i < 8; i++) assign c_pmpaddr[i] = 32'd0;
  logic pend; logic [2:0] pmip, high;
  always_ff @(posedge clk) begin
    if (dwe && !rst) for (int i = 0; i < 4; i++) if (dbe[i]) memc[da[17:2]][8*i +: 8] <= dw[8*i +: 8];
    x_wv <= dwe && !rst; x_wa <= da; x_wd <= dw; x_wb <= dbe; x_rv <= ev; high <= ev ? '1 : high & irq;
    if (ev) begin
      x_scw <= c.u.g_hart[0].u_hart.is_sc && c.u.g_hart[0].u_hart.amo_we; x_rpc <= cpc; x_rin <= cin; x_rwe <= cwe; x_rrd <= crd; x_rval <= cval; x_rtrap <= trap; x_rmip <= irq; x_rimip <= pmip; x_rirq <= pend; x_rhigh <= high & irq; pend <= 1'b0;
      x_prv <= c.u.g_hart[0].u_hart.u_csr.priv; x_mie <= c.u.g_hart[0].u_hart.u_csr.mie; x_mtvec <= c.u.g_hart[0].u_hart.u_csr.mtvec; x_mscratch <= c.u.g_hart[0].u_hart.u_csr.mscratch; x_mepc <= c.u.g_hart[0].u_hart.u_csr.mepc; x_mcause <= c.u.g_hart[0].u_hart.u_csr.mcause; x_mtval <= c.u.g_hart[0].u_hart.u_csr.mtval;
      x_mstatus <= {1'b0, c.u.g_hart[0].u_hart.u_csr.mstatus[30:13], 2'b11, c.u.g_hart[0].u_hart.u_csr.mstatus[10:0]};   // as software reads it
    end
    if (c.u.g_hart[0].u_hart.take_irq) begin pend <= 1'b1; pmip <= irq; end
    if (rst) begin pend <= 1'b0; x_rirq <= 1'b0; x_rv <= 1'b0; x_wv <= 1'b0; high <= '0; end
  end
  one_hart #(.BUSY(STALL)) c (.clk, .rst, .imem_addr(ia), .imem_en(ien), .imem_rdata(ir),
    .dmem_addr(da), .dmem_re(dre), .dmem_we(dwe), .dmem_be(dbe), .dmem_wdata(dw), .dmem_rdata(dr), .irq_timer(irq[0]), .irq_soft(irq[1]), .irq_ext(irq[2]),
    .retire_valid(cv), .retire_pc(cpc), .retire_instr(cin), .retire_rd_we(cwe), .retire_rd(crd), .retire_rd_val(cval),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(), .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done());
endmodule
