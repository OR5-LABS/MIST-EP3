// Inserted into mist_ep3_core: the bus rules, and SC writes only with a live reservation.
`define RULE assert
`include "bus_rules.svh"
  // what the SoC guarantees (proved in soc.sv): the granted hart is the only one that writes in that cycle, and
  // nobody writes between a locked read and its write
  always_comb if (!rst) begin
    if (dmem_gnt || amo_gnt) assume (!snoop_we);
    assume (!dmem_gnt || dmem_re || dmem_we); assume (!amo_gnt || amo_req);
    if (dmem_we && bus_lock) assume (!snoop_we);
  end
  logic fv_past = 1'b0, fv_live; logic [29:0] fv_word;          // set by LR; ended by a write of another hart and by any SC
  always_ff @(posedge clk) begin
    fv_past <= 1'b1;
    if (rst) fv_live <= 1'b0;
    else begin
      if (state == S_AMOLD && dmem_gnt && is_lr) begin fv_live <= 1'b1; fv_word <= a_q[31:2]; end
      else if ((state == S_AMOLD && dmem_gnt && is_sc && !sc_ok) || (state == S_AMOST && dmem_gnt && is_sc) || (snoop_we && snoop_addr[31:2] == fv_word)) fv_live <= 1'b0;
    end
  end
  always_comb begin
    if (!fv_past) assume (rst);
    if (fv_past && !rst) begin
      assert (state <= S_DBG_HALT);
      if (state == S_AMOLD || state == S_AMOST) assert (is_stdamo && !illegal && !amo_mis && a_q[1:0] == 2'b00);
      if (state == S_AMO) assert (is_custom && !illegal && !amo_mis);
      if (state == S_LOAD) assert (is_load); if (state == S_STORE) assert (is_store);
      if (beat2) assert (state == S_LOAD || state == S_STORE);
      if (state == S_AMOST) assert (!is_lr && fv_p_lock && !resv_valid);
      if (resv_valid) assert (fv_live && fv_word == resv_word);
      if (state == S_AMOST && is_sc) SC_live: assert (fv_live && fv_word == a_q[31:2]);
    end
  end
