// The rules that a hart keeps on the bus. smp_atomic.sh proves them for mist_ep3_core (`RULE = assert) and
// uses them for the harts in the proof of the SoC (`RULE = assume).
  logic fv_p_re, fv_p_we, fv_p_amo, fv_p_lock, fv_p_gnt, fv_p_rst = 1'b1; logic [31:0] fv_p_addr, fv_p_aaddr; logic [2:0] fv_p_op;
  wire  fv_want = dmem_re || dmem_we || amo_req;
  always_ff @(posedge clk) begin
    fv_p_rst <= rst; fv_p_re <= dmem_re; fv_p_we <= dmem_we; fv_p_amo <= amo_req; fv_p_lock <= bus_lock; fv_p_gnt <= dmem_gnt || amo_gnt;
    fv_p_addr <= dmem_addr; fv_p_aaddr <= amo_addr; fv_p_op <= amo_op;
  end
  always_comb if (!rst) begin
    `RULE (32'(dmem_re) + 32'(dmem_we) + 32'(amo_req) <= 1);                              // one request at a time
    `RULE (!bus_lock || dmem_re || dmem_we);                                              // the lock belongs to a request
    `RULE (!amo_req || (amo_op != 3'b100 && amo_op < 3'b110 && dmem_addr[31:2] == amo_addr[31:2]));
    if (fv_p_rst) `RULE (!fv_want);
    else begin
      if ((fv_p_re || fv_p_we || fv_p_amo) && !fv_p_gnt)                                  // a request stays until it is granted
        `RULE (dmem_re == fv_p_re && dmem_we == fv_p_we && amo_req == fv_p_amo && bus_lock == fv_p_lock && dmem_addr == fv_p_addr && amo_addr == fv_p_aaddr && amo_op == fv_p_op);
      if (fv_p_gnt && fv_p_lock && fv_p_re)                                               // a locked read is followed at once by its write, or by nothing
        `RULE ((dmem_we && bus_lock && dmem_addr == fv_p_addr) || !fv_want);
      if (fv_p_gnt && fv_p_lock && fv_p_we) `RULE (!fv_want);
      if (dmem_we && bus_lock) `RULE ((fv_p_gnt && fv_p_lock && fv_p_re) || (!fv_p_gnt && fv_p_lock && fv_p_we));   // no locked write without its read
    end
  end
