// NH harts of MIST-EP3 with their SoC, and what the checker needs to see
module dut #(parameter int NH = 4) (input wire clk, rst, output wire [NH-1:0] gnt, re, we, amo, rv, rwe, output wire [31:0] rpc [0:NH-1], rval [0:NH-1], output wire [4:0] rrd [0:NH-1]);
  mist_ep3_soc #(.NH(NH)) s (.clk, .rst, .tohost(), .tohost_we(), .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val());
  assign gnt = s.gnt;
  for (genvar i = 0; i < NH; i++) begin
    assign re[i] = s.h_dmem_re[i], we[i] = s.h_dmem_we[i], amo[i] = s.h_amo_req[i], rv[i] = s.h_ret_v[i], rwe[i] = s.h_ret_we[i];
    assign rpc[i] = s.h_ret_pc[i], rval[i] = s.h_ret_val[i], rrd[i] = s.h_ret_rd[i];
  end
endmodule
