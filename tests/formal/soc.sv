// Inserted into mist_ep3_soc, whose harts are replaced by ones that do anything within the bus rules.
  logic fv_past = 1'b0; always_ff @(posedge clk) fv_past <= 1'b1;
  logic fv_rmw; int unsigned fv_own;                            // last cycle, hart fv_own was granted a locked read
  logic [NH-1:0] fv_live; logic [29:0] fv_word [NH];            // MLR reservations, in shared memory only: ended by any write to the word
  logic [3:0] fv_wait [NH];                                     // cycles that a request has been waiting
  wire  fv_wr = (|gnt) && ((h_dmem_we[sel_idx] && (in_dram || in_smp)) || (h_amo_req[sel_idx] && in_dram && (h_amo_op[sel_idx] == 3'd0 || h_amo_op[sel_idx] == 3'd1 || h_amo_op[sel_idx] == 3'd2 || (h_amo_op[sel_idx] == 3'd5 && h_amo_rdata[sel_idx] == 32'd0))));
  wire [29:0] fv_wa = h_dmem_addr[sel_idx][31:2];               // for a custom atomic the same as amo_addr
  always_ff @(posedge clk) begin
    fv_rmw <= !rst && |gnt && h_dmem_re[sel_idx] && h_bus_lock[sel_idx]; fv_own <= 32'(sel_idx);
    for (int h = 0; h < NH; h++) begin
      if (rst) begin fv_live[h] <= 1'b0; fv_wait[h] <= 4'd0; end
      else begin
        if (gnt[h] && h_amo_req[h] && h_amo_op[h] == 3'd3 && in_dram) begin fv_live[h] <= 1'b1; fv_word[h] <= h_amo_addr[h][31:2]; end
        else if (fv_wr && in_dram && fv_wa == fv_word[h]) fv_live[h] <= 1'b0;
        fv_wait[h] <= (want[h] && !gnt[h]) ? fv_wait[h] + 4'd1 : 4'd0;
      end
    end
  end
  function automatic int fv_dist(input int h); fv_dist = (h - int'(rr) + NH) % NH; endfunction     // harts that come before h
  always_comb begin
    if (!fv_past) assume (rst);
    if (fv_past && !rst) begin
`ifndef FV_OLD
      assert (32'(rr) < NH && 32'(lock_hart) < NH);
      if (fv_rmw) assert (lock_held && 32'(lock_hart) == fv_own && fv_own < NH);
`endif
      ONE: assert ($onehot0(gnt) && ((gnt & ~want) == '0) && ((|want) == (|gnt)));               // at most one hart is served, and one if anybody asks
      if (lock_active) OWNER: assert (want[lock_hart] && gnt == (NH'(1) << lock_hart));          // the owner of the lock is served, nobody else
      for (int h = 0; h < NH; h++) begin
        if (fv_rmw && 32'(h) == fv_own && h_dmem_we[h]) assert (gnt == (NH'(1) << h));   // the write follows its read directly
`ifndef FV_OLD
        if (h_dmem_we[h] && h_bus_lock[h]) assert (lock_active && 32'(lock_hart) == h);
`endif
        // what hart.sv assumes
        if (gnt[h]) assert (!h_snoop_we[h]);
        if (h_dmem_we[h] && h_bus_lock[h]) assert (!h_snoop_we[h]);
        // every write is announced to all other harts, with its word
        if (fv_wr && !gnt[h]) assert (h_snoop_we[h] && h_snoop_addr[h][31:2] == fv_wa);
        // the custom pair
`ifndef FV_OLD
        if (resv_valid[h]) assert (fv_live[h] && fv_word[h] == resv_addr[h]);
`endif
        if (gnt[h] && h_amo_req[h] && h_amo_op[h] == 3'd5 && h_amo_rdata[h] == 32'd0) assert (fv_live[h] && fv_word[h] == h_amo_addr[h][31:2]);
        // nobody waits longer than one transaction of every other hart
        assert (32'(fv_wait[h]) <= 2 * (NH - 1));
`ifndef FV_OLD
        if (want[h]) assert (32'(fv_wait[h]) + (lock_active ? 32'd1 : 32'd0) <= 2 * (NH - 1 - fv_dist(h)) || (lock_active && 32'(lock_hart) == h));
        else assert (fv_wait[h] == 4'd0);
`endif
      end
    end
  end
`ifdef FV_COVER
  always_comb if (fv_past && !rst) begin
    V_rmw:   cover (fv_rmw && |gnt && h_dmem_we[sel_idx] && h_bus_lock[sel_idx]);
    V_msc:   cover (h_amo_gnt[0] && h_amo_op[0] == 3'd5 && h_amo_rdata[0] == 32'd0);
    V_wait:  cover (32'(fv_wait[0]) == 2 * (NH - 1));
  end
`endif
