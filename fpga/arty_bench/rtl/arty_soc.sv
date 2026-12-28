// arty_soc.sv - benchmark SoC for MIST-EP3 on the Digilent Arty A7-100T.
// Block RAMs with synchronous read: address in one cycle, data in the next, no wait states. Writes to
// the devices take effect one cycle later.
//   0x0000_0000 IMEM 64 KB (code, rodata, .data image; data port read-only): one copy for each pair of harts, one for the data port
//   0x8000_0000 DRAM 32 KB (DRAM_WORDS)
//   0x1000_0000 W: UART TX byte        0x1000_0004 R: bit0 = TX busy
//   0x2000_0000 W: done/result (LEDs)  0x2000_0008 R: free-running cycle counter
module arty_soc #(
  parameter int    CLK_HZ     = 100_000_000,
  parameter int    BAUD       = 115_200,
  parameter int    NH         = 4,             // number of harts
  parameter int    IMEM_WORDS = 16384,
  parameter int    DRAM_WORDS = 8192,
  parameter        MEMFILE    = "firmware.mem"
)(
  input  wire         clk,
  input  wire         rst,
  output wire         serial_tx,
  output logic [31:0] result,
  output logic        done
);
  localparam int IAW = $clog2(IMEM_WORDS), DAW = $clog2(DRAM_WORDS);

  logic [31:0] ia [0:NH-1], id [0:NH-1], dmem_addr, dmem_wdata, dmem_rdata;
  logic [NH-1:0] ien; logic dmem_re, dmem_we; logic [3:0] dmem_be;
  mist_ep3_core #(.NH(NH)) u_core (
    .clk, .rst, .imem_addr(ia), .imem_en(ien), .imem_rdata(id), .dmem_addr, .dmem_wdata, .dmem_re, .dmem_we, .dmem_be, .dmem_rdata, .dmem_hart(),
    .irq_timer('0), .irq_soft('0), .irq_ext('0), .retire_valid(), .retire_rd_we(), .retire_pc(), .retire_instr(), .retire_rd_val(), .retire_rd(),
    .dbg_haltreq('0), .dbg_resumereq('0), .dbg_ar_valid('0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0), .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0),
    .dbg_halted(), .dbg_ar_done(), .dbg_ar_rdata());

  // ---- memories ----------------------------------------------------------
  logic [31:0] imem_q, dram_q;
  for (genvar p = 0; p < (NH + 1) / 2; p++) begin : g_imem
    (* ram_style = "block" *) logic [31:0] imem [0:IMEM_WORDS-1];
    initial $readmemh(MEMFILE, imem);
    logic [31:0] q0, q1;
    always_ff @(posedge clk) if (ien[2*p]) q0 <= imem[ia[2*p][IAW+1:2]];
    assign id[2*p] = q0;
    if (2*p + 1 < NH) begin
      always_ff @(posedge clk) if (ien[2*p+1]) q1 <= imem[ia[2*p+1][IAW+1:2]];
      assign id[2*p+1] = q1;
    end
  end
  (* ram_style = "block" *) logic [31:0] imem_d [0:IMEM_WORDS-1];
  initial $readmemh(MEMFILE, imem_d);
  always_ff @(posedge clk) if (dmem_re) imem_q <= imem_d[dmem_addr[IAW+1:2]];
  (* ram_style = "block" *) logic [31:0] dram [0:DRAM_WORDS-1];
  wire [DAW-1:0] didx = dmem_addr[DAW+1:2];
  always_ff @(posedge clk) begin
    for (int i = 0; i < 4; i++)
      if (dmem_we && dmem_addr[31] && dmem_be[i]) dram[didx][8*i +: 8] <= dmem_wdata[8*i +: 8];
    if (dmem_re) dram_q <= dram[didx];
  end

  // device writes, registered
  logic        dev_we;
  logic [31:0] dev_addr, dev_data;
  always_ff @(posedge clk) begin dev_we <= dmem_we && !rst && !dmem_addr[31]; dev_addr <= dmem_addr; dev_data <= dmem_wdata; end

  // ---- peripherals --------------------------------------------------------
  logic [31:0] cycles;
  always_ff @(posedge clk) cycles <= rst ? 32'd0 : cycles + 32'd1;
  wire tx_write   = dev_we && dev_addr[31:28] == 4'h1 && !dev_addr[2];
  wire done_write = dev_we && dev_addr[31:28] == 4'h2 && !dev_addr[3];

  localparam int DIV = CLK_HZ / BAUD;
  logic [9:0] tx_shift;
  logic [3:0] tx_bits;
  logic [15:0] tx_cnt;
  wire tx_busy     = (tx_bits != 0);
  assign serial_tx = tx_busy ? tx_shift[0] : 1'b1;
  always_ff @(posedge clk) begin
    if (rst) begin
      tx_bits <= 0; tx_cnt <= 0; tx_shift <= '1;
    end else if (tx_write && !tx_busy) begin
      tx_shift <= {1'b1, dev_data[7:0], 1'b0}; tx_bits <= 4'd10; tx_cnt <= 16'(DIV-1);
    end else if (tx_busy) begin
      if (tx_cnt == 0) begin
        tx_shift <= {1'b1, tx_shift[9:1]}; tx_bits <= tx_bits - 4'd1; tx_cnt <= 16'(DIV-1);
      end else tx_cnt <= tx_cnt - 16'd1;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) begin done <= 1'b0; result <= '0; end
    else if (done_write) begin done <= 1'b1; result <= dev_data; end
  end

  logic [3:0] sel_q;                        // region of the read in progress
  always_ff @(posedge clk) if (dmem_re) sel_q <= dmem_addr[31:28];
  assign dmem_rdata = sel_q[3] ? dram_q :
                      sel_q[0] ? {31'd0, tx_busy} :
                      sel_q[1] ? cycles : imem_q;

`ifdef VERILATOR
  always @(posedge clk) if (!rst && tx_write && !tx_busy) $write("%c", dev_data[7:0]);
`endif
endmodule
