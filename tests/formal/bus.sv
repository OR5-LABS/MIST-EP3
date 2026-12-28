// Inserted into mist_ep3_bus. The harts do anything within the rules that hart.sv proves for them.
  logic fv_past = 1'b0; always_ff @(posedge clk) fv_past <= 1'b1;
  logic [NH-1:0] fv_plock, fv_pend, fv_load, fv_pgnt;          // request not served yet; a load that has not taken its data; a read was served in the last cycle
  logic [31:0] fv_a [0:NH-1], fv_d [0:NH-1]; logic [3:0] fv_b [0:NH-1]; logic [NH-1:0] fv_w;
  logic [NH-1:0] fv_seen [0:NH-1];                              // fv_seen[h][j]: j has won while h was asking
  wire  [NH-1:0] fv_win = held ? '0 : rr;                       // wins of the arbitration
  always_ff @(posedge clk) begin
    fv_plock <= rst ? '0 : h_lock; fv_pgnt <= rst ? '0 : m_gnt & ~w;
    for (int h = 0; h < NH; h++) begin
      if (rst) begin fv_pend[h] <= 1'b0; fv_load[h] <= 1'b0; fv_seen[h] <= '0; end
      else begin
        if (h_re[h] || h_we[h]) begin fv_pend[h] <= 1'b1; fv_a[h] <= h_addr[h]; fv_d[h] <= h_wdata[h]; fv_b[h] <= h_be[h]; fv_w[h] <= h_we[h]; end
        else if (m_gnt[h]) fv_pend[h] <= 1'b0;
        if (h_re[h]) fv_load[h] <= 1'b1; else if (!h_stall[h]) fv_load[h] <= 1'b0;
        fv_seen[h] <= (ask[h] && !fv_win[h]) ? fv_seen[h] | fv_win : '0;
      end
    end
  end
  function automatic int fv_dist(input int h); fv_dist = 0; for (int k = 0; k < NH; k++) if (first[k]) fv_dist = (h - k + NH) % NH; endfunction     // harts that come before h
  always_comb begin
    if (!fv_past) assume (rst);
    if (fv_past && !rst) begin
      for (int h = 0; h < NH; h++) begin                          // the rules of a hart
        assume (!(h_re[h] && h_we[h]));
        if (h_re[h] || h_we[h]) assume (!h_stall[h] && (!h_lock[h] || h_own[h]));
        if (h_lock[h] && !fv_plock[h]) assume (!h_stall[h]);
      end
      // supporting facts
      assert ($onehot(first)); assert (v == fv_pend);
      for (int h = 0; h < NH; h++) begin
        if (v[h]) assert (a[h] == fv_a[h] && d[h] == fv_d[h] && b[h] == fv_b[h] && w[h] == fv_w[h]);
        if (fv_load[h] && !fv_pgnt[h]) assert (v[h] && !w[h]);
        if (fv_load[h] && fv_pgnt[h]) assert (!v[h]);
        for (int j = 0; j < NH; j++) if (fv_seen[h][j]) assert (j != h && fv_dist(j) > fv_dist(h));
        assert (!fv_seen[h][h]);
      end
      // one hart at a time, and only for a request it has made
      ONE: assert ($onehot0(m_gnt) && (m_gnt & ~v) == '0 && !(m_re && m_we) && (m_re || m_we) == (|m_gnt));
      OWN1: assert ($onehot0(h_own));
      for (int h = 0; h < NH; h++) begin
        // sole ownership: nobody else gets the memory
        if (h_own[h]) assert ((m_gnt & ~(NH'(1) << h)) == '0);
        // a request is served as it was made
        if (m_gnt[h]) assert (m_addr == fv_a[h] && m_we == fv_w[h] && (!m_we || (m_wdata == fv_d[h] && m_be == fv_b[h])));
        // a load goes on exactly one cycle after it was served, a store not before it is served
        if (fv_load[h] && !h_stall[h]) assert (fv_pgnt[h]);
        if (fv_pend[h] && fv_w[h] && !h_stall[h]) assert (m_gnt[h]);
        if (!fv_pend[h] && !fv_load[h]) assert (!h_stall[h]);
        // nobody is overtaken twice by the same hart, and somebody is served whenever somebody asks
        for (int j = 0; j < NH; j++) if (fv_win[j] && j != h && ask[h]) assert (!fv_seen[h][j]);
      end
      if (|ask && !held) SERVE: assert ($onehot(rr) && (rr & ~ask) == '0);
    end
  end
  // ownership lasts while the lock is held or an access of the owner is left; it is given only to a hart that asks
  logic [NH-1:0] fv_keep, fv_powned, fv_pwant; logic fv_ok = 1'b0;
  always_ff @(posedge clk) begin fv_ok <= fv_past && !rst; fv_powned <= h_own; fv_pwant <= h_lock; fv_keep <= h_own & (h_lock | (v & ~m_gnt) | h_we | h_re); end
  always_comb if (fv_ok) begin
    KEEP: assert ((fv_keep & ~h_own) == '0);
    GIVEN: assert ((h_own & ~fv_powned & ~fv_pwant) == '0);
  end
`ifdef FV_COVER
  always_comb if (fv_past && !rst) begin
    V_own:  cover (h_own[0] && m_gnt[0] && m_we && ask[1]);
    V_all:  cover (&ask);
    V_seen: cover (&(fv_seen[0] | NH'(1)));
  end
`endif
