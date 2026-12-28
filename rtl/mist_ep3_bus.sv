// ============================================================================
// mist_ep3_bus.sv — one synchronous data memory for NH harts.
//
// Every hart has one request register. A request goes into it in the cycle in which the
// hart presents it, takes part in the arbitration from the next cycle on, and is then
// done in one cycle on the memory port. Everything here starts from registers.
//   store  the hart goes on at once if the store is done in the first possible cycle
//   load   the data is there one cycle after the grant
// h_stall holds the hart until its request is done, so the accesses of a hart reach the memory
// in program order, and all harts see one order of all accesses (sequential consistency).
//
// Ownership, for atomics: a hart that raises h_lock takes part in the arbitration like a
// request. When it wins, h_own follows, and until the lock falls and its last access is done, no
// other hart gets the memory. Round robin: the hart after the last winner is first.
// ============================================================================
module mist_ep3_bus #(
  parameter int NH = 4
)(
  input  logic                clk, rst,
  input  logic [NH-1:0]       h_re, h_we, h_lock,
  input  logic [31:0]         h_addr [0:NH-1], h_wdata [0:NH-1],
  input  logic [3:0]          h_be [0:NH-1],
  output logic [NH-1:0]       h_stall, h_own,
  // memory port: address in one cycle, m_rdata in the next
  output logic                m_re, m_we,
  output logic [31:0]         m_addr, m_wdata,
  output logic [3:0]          m_be,
  output logic [NH-1:0]       m_gnt          // hart of this access (one bit), for the write notice to the others
);
  localparam int W = $clog2(NH);
  logic [NH-1:0] v, w;                       // request register: full, it is a store
  logic [31:0]   a [0:NH-1], d [0:NH-1];
  logic [3:0]    b [0:NH-1];
  logic [NH-1:0] first;                      // the hart that has priority (one bit)

  // ---- who wants the memory: requests, and locks that are not owned yet ------------
  wire [NH-1:0] ask  = v | (h_lock & ~h_own);
  wire          held = |h_own;
  // the first one from `first` on, in a ring: x & -x on two copies
  wire [2*NH-1:0] two  = {ask, ask} & ~({{NH{1'b0}}, first} - 1'b1);
  wire [2*NH-1:0] low  = two & (~two + 1'b1);
  wire [NH-1:0]   rr   = low[NH-1:0] | low[2*NH-1:NH];
  wire [NH-1:0]   win  = held ? h_own : rr;
  assign m_gnt = win & v;

  always_comb begin
    m_addr = '0; m_wdata = '0; m_be = '0;
    for (int i = 0; i < NH; i++) if (win[i]) begin m_addr |= a[i]; m_wdata |= d[i]; m_be |= b[i]; end
  end
  assign m_re = |(m_gnt & ~w);
  assign m_we = |(m_gnt & w);
  // a load waits one cycle more, for the data
  assign h_stall = v & ~(m_gnt & w);

  always_ff @(posedge clk) begin
    if (rst) begin
      v <= '0; h_own <= '0; first <= NH'(1);
    end else begin
      v <= (v & ~m_gnt) | h_re | h_we;
      // ownership starts when the lock wins, not with a request that is still in the register, and ends when the lock
      // has fallen and nothing of this hart is left
      h_own <= held ? h_own & (h_lock | v & ~m_gnt | h_we | h_re) : rr & h_lock & ~v;
      if (!held && |rr) first <= {rr[NH-2:0], rr[NH-1]};
    end
    for (int i = 0; i < NH; i++) if (h_re[i] | h_we[i]) begin w[i] <= h_we[i]; a[i] <= h_addr[i]; d[i] <= h_wdata[i]; b[i] <= h_be[i]; end
  end
endmodule
