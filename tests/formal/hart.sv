// Inserted into mist_es_core with SMP = 1: the rules that a hart keeps on the bus, and SC writes only with a live reservation.
// The register file, the multiplier and the instructions are arbitrary.
  logic fv_past = 1'b0, fv_plock, fv_pown, fv_out;              // fv_out: a request whose end the hart has not seen
  logic fv_live; logic [29:0] fv_word;                          // set by LR; ended by a write of another hart and by any SC
  wire  fv_req = dmem_re || dmem_we;
  always_ff @(posedge clk) begin
    fv_past <= 1'b1; fv_plock <= !rst && bus_lock; fv_pown <= !rst && bus_own;
    if (rst) begin fv_out <= 1'b0; fv_live <= 1'b0; end
    else begin
      fv_out <= fv_req || (fv_out && mem_stall);
      if (state == S_LOAD && is_lr && !mem_stall) begin fv_live <= 1'b1; fv_word <= ea_q[31:2]; end
      else if ((state == S_AMO1 && is_sc && bus_own) || (snoop_we && snoop_addr == fv_word)) fv_live <= 1'b0;
    end
  end
  always_comb begin
    if (!fv_past) assume (rst);
    if (fv_past && !rst) begin
      // what the bus guarantees (proved in bus.sv)
      if (!fv_out) assume (!mem_stall);
      if (fv_pown && fv_plock) assume (bus_own);
      if (bus_own && !fv_pown) assume (fv_plock);
      if (bus_own) assume (!snoop_we);
      // supporting facts
      assert (state <= S_AMO4);
      assert (state != S_MEM && state != S_MEMB && state != S_ACC && state != S_FIX);      // only with PMP or ECC
      assert (!if_fault && (!dbg_mode || state == S_HALTED));
      if (state == S_EXEC || state == S_AMO1 || state == S_AMO3 || state == S_AMO4 || state == S_MD || state == S_TRAP1 || state == S_TRAP2 || state == S_TRAP3) assert (!fv_out);
      if (state == S_AMO1 || state == S_AMO2 || state == S_AMO3 || state == S_AMO4) assert (d_is_amo);
      if (state == S_LOAD) assert (d_mem_re || is_lr);
      if (state == S_LOAD2) assert (d_mem_re && !d_is_amo);
      if (state == S_STORE2) assert (d_mem_we && !d_is_amo);
      if (state == S_MD) assert (d_is_md && !d_is_amo);
      if (state == S_AMO2 || state == S_AMO3 || state == S_AMO4) assert (!is_sc && !is_lr);
      if (state == S_LOAD && is_lr) assert (d_is_amo && ea_q[1:0] == 2'b00);
      if (state == S_AMO1 || state == S_AMO2 || state == S_AMO3 || state == S_AMO4) assert (ea_q[1:0] == 2'b00);
      if (resv_valid) assert (fv_live && fv_word == resv_addr);
      // the rules
      ONE:   assert (!(dmem_re && dmem_we));
      if (fv_req) WAITS: assert (!mem_stall && (!bus_lock || bus_own));
      if (bus_lock && !fv_plock) RISE: assert (!mem_stall);
      // an atomic owns the memory from its read to its write, LR until the reservation is set
      if (state == S_AMO2 || state == S_AMO3 || state == S_AMO4 || (state == S_LOAD && is_lr)) HOLDS: assert (bus_lock && bus_own);
      if (state == S_AMO1 && fv_req) FIRST: assert (bus_own);
      if (state == S_AMO1 && is_sc && dmem_we) LIVE: assert (fv_live && fv_word == ea_q[31:2]);
      if (state == S_AMO4) WORD: assert (dmem_we && dmem_addr[31:2] == ea_q[31:2] && dmem_be == 4'hF);
    end
  end
`ifdef FV_COVER
  always_comb if (fv_past && !rst) begin
    V_sc:  cover (state == S_AMO1 && is_sc && dmem_we);
    V_amo: cover (state == S_AMO4);
  end
`endif
