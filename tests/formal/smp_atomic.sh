#!/usr/bin/env bash
# smp_atomic.sh <work dir> [repo dir] [cover] : unbounded proof (k-induction) in two parts.
#   hart   mist_ep3_core keeps the rules of bus_rules.svh, and SC writes only with a live reservation. The register
#          file, the multiplier and the instructions are arbitrary.
#   soc    mist_ep3_soc with 2, 3 and 4 harts that do anything within those rules: a read-modify-write is not
#          interrupted, every write reaches all reservations, and the wait for the bus is bounded.
# OLD=1: only the properties, without the supporting facts, to see what an RTL with a bug violates.
# Needs yosys with the slang frontend, yosys-smtbmc and an SMT solver (SOLVER, default boolector).
set -uo pipefail
W=$1; H=$(cd "$(dirname "$0")" && pwd); R=${2:-$H/../..}; M=${3:-prove}; S=${SOLVER:-boolector}; T=${T:-6}; rm -rf "$W"; mkdir -p "$W"; G=$R/shared/three_sipp_esr/rtl; e=0
cp "$G"/three_sipp_esr_{pkg,alu,immgen,rvc}.sv "$R"/rtl/mist_ep3_{core,soc}.sv "$H/bus_rules.svh" "$W/"
python3 - "$W" "$H" <<'PY'
import sys, re
W, H = sys.argv[1:]; c = open(W + "/mist_ep3_core.sv").read(); s = open(W + "/mist_ep3_soc.sv").read()
i = c.rindex("endmodule"); open(W + "/hart.sv", "w").write(c[:i] + open(H + "/hart.sv").read() + c[i:])
j = c.index("  // custom-0 opcode"); k = c.index(");\n  // custom-0 opcode") + 3                 # the header of the hart; its outputs stay undriven
open(W + "/any_hart.sv", "w").write(c[:k] + '`define RULE assume\n`include "bus_rules.svh"\nendmodule\n')
o = "assign h_imem_rdata[gi] = imem[iidx];"; assert s.count(o) == 1; s = s.replace(o, "")          # instructions do not matter here
i = s.rindex("endmodule"); open(W + "/soc.sv", "w").write(s[:i] + open(H + "/soc.sv").read() + s[i:])
open(W + "/cells.sv", "w").write('''module three_sipp_esr_muldiv import three_sipp_esr_pkg::*; (input logic clk, rst, start, input md_op_e op, input logic [31:0] a, b, output logic busy, done, output logic [31:0] result);
  wire [33:0] any_value; assign {busy, done, result} = any_value;
endmodule
module three_sipp_esr_regfile #(parameter bit WRITE_FIRST = 1) (input logic clk, input logic [4:0] ra1, ra2, output logic [31:0] rd1, rd2, input logic we, input logic [4:0] wa, input logic [31:0] wd);
  wire [63:0] any_value; assign {rd1, rd2} = any_value;
endmodule
''')
PY
part() { # name, top, files, options, induction depth
  local w=$W/$1; mkdir -p $w; local D=""; [ $M = cover ] && D="-D FV_COVER"; [ -n "${OLD:-}" ] && D="$D -D FV_OLD"
  yosys -q -l $w/yosys.log -p "read_slang --single-unit --allow-use-before-declare --top $2 $D $4 -I $W $3; hierarchy -top $2; proc; setundef -undriven -anyseq; prep -flatten -top $2; setundef -undriven -anyseq; chformal -lower; memory_map -formal; opt -full; async2sync; dffunmap; opt_clean; write_smt2 -wires $w/m.smt2" > /dev/null 2>&1 || { echo "$1: ELABORATION FAILED"; grep -m5 -i error $w/yosys.log; return 1; }
  if [ $M = cover ]; then yosys-smtbmc --noprogress -s $S -c -t 14 $w/m.smt2 > $w/cover.txt 2>&1; grep -E 'Reached|Unreached|Status' $w/cover.txt | sed "s/^/$1 /"; return; fi
  yosys-smtbmc --noprogress -s $S -t $T --dump-vcd $w/base.vcd $w/m.smt2 > $w/base.txt 2>&1; local b=$(grep -oE 'Status: \w+' $w/base.txt | tail -1)
  yosys-smtbmc --noprogress -s $S -i -t $5 --dump-vcd $w/ind.vcd $w/m.smt2 > $w/ind.txt 2>&1; local i=$(grep -oE 'Status: \w+' $w/ind.txt | tail -1)
  [ "$b $i" = "Status: PASSED Status: PASSED" ] && { echo "$1: PROVED (k=$5)"; return 0; }
  grep -h 'Assert failed' $w/base.txt $w/ind.txt | head -3; echo "$1: NOT PROVED (base ${b#Status: }, induction ${i#Status: }, k=$5)"; return 1
}
P=$W/three_sipp_esr_pkg.sv
[ $M = cover ] || part hart mist_ep3_core "$P $W/three_sipp_esr_alu.sv $W/three_sipp_esr_immgen.sv $W/three_sipp_esr_rvc.sv $W/cells.sv $W/hart.sv" "" 2 || e=1
for n in 2 3 4; do part soc$n mist_ep3_soc "$P $W/any_hart.sv $W/soc.sv" "-G NH=$n -G DRAM_WORDS=4 -G IMEM_WORDS=4" 2 || e=1; done
exit $e
