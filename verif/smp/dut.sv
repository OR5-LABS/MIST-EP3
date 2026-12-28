// NH harts of MIST-EP3 with their SoC, and what the checker needs to see. gnt and the access: now; the trace: one cycle later
module dut #(parameter int NH = 4) (input wire clk, rst, output wire [NH-1:0] req, gnt, output wire we, output wire [31:0] ma, md, output wire [3:0] mb,
  output logic [NH-1:0] rv, rwe, output logic [31:0] rpc [0:NH-1], rval [0:NH-1], output logic [4:0] rrd [0:NH-1], output logic [NH-1:0] trap);
  mist_ep3_soc #(.NH(NH)) s (.clk, .rst, .tohost(), .tohost_we(), .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val());
  assign req = s.u_core.u_bus.v, gnt = s.u_core.dmem_hart, we = s.we, ma = s.a, md = s.wd, mb = s.be;
  for (genvar i = 0; i < NH; i++) always_ff @(posedge clk) begin
    rv[i] <= !rst && s.h_rv[i]; rwe[i] <= s.h_rwe[i]; rpc[i] <= s.h_pc[i]; rval[i] <= s.h_val[i]; rrd[i] <= s.h_rd[i]; trap[i] <= s.u_core.g_hart[i].u_hart.trap;
  end
endmodule
