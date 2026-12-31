#!/usr/bin/env bash
# smp_atomic.sh <work dir> [repo dir] [cover] : unbounded proof (k-induction) in two parts.
#   hart   mist_es_core with SMP = 1 keeps the rules of the bus, owns the memory from the read of an atomic to its write, and SC
#          writes only with a live reservation. Register file, multiplier and instructions are arbitrary.
#   bus    mist_ep3_bus with 2, 3 and 4 harts that do anything within those rules: one access at a time, unchanged and in order;
#          nobody else while a hart owns the memory; nobody is overtaken twice by the same hart.
# Each part assumes the rules that the other one proves.
# Needs yosys with the slang frontend, yosys-smtbmc and an SMT solver (SOLVER, default boolector).
set -uo pipefail
W=$1; H=$(cd "$(dirname "$0")" && pwd); R=${2:-$H/../..}; M=${3:-prove}; S=${SOLVER:-boolector}; T=${T:-8}; rm -rf "$W"; mkdir -p "$W"; W=$(realpath "$W"); K=$R/shared/mist_es/rtl; e=0
cp "$K"/*.sv "$R"/rtl/mist_ep3_bus.sv "$W/"; rm -f "$W"/mist_es_{muldiv,regfile,regfile_ecc,soc,debug}.sv
python3 - "$W" "$H" <<'PY'
import sys
W, H = sys.argv[1:]
for m, t in (("mist_es_core", "hart"), ("mist_ep3_bus", "bus")):
    c = open(f"{W}/{m}.sv").read(); i = c.rindex("endmodule"); open(f"{W}/{m}.sv", "w").write(c[:i] + open(f"{H}/{t}.sv").read() + c[i:])
PY
{ sed -n '/^module/,/^);/p' "$K/mist_es_muldiv.sv"; echo "endmodule"; sed -n '/^module/,/^);/p' "$K/mist_es_regfile.sv"; echo "endmodule"; } > "$W/cells.sv"     # outputs stay undriven: any value
part() { # name, top, files, options, induction depth
  local w=$W/$1; mkdir -p "$w"; local D=""; [ "$M" = cover ] && D="-D FV_COVER"
  yosys -q -l "$w/yosys.log" -p "read_slang --single-unit --allow-use-before-declare --top $2 $D $4 -I $W $3; hierarchy -top $2; proc; setundef -undriven -anyseq; prep -flatten -top $2; setundef -undriven -anyseq; chformal -lower; memory_map -formal; opt -full; async2sync; dffunmap; opt_clean; write_smt2 -wires $w/m.smt2" > "$w/out.txt" 2>&1 || { echo "$1: ELABORATION FAILED"; grep -h -m8 -i error "$w/yosys.log" "$w/out.txt"; return 1; }
  if [ "$M" = cover ]; then yosys-smtbmc --noprogress -s $S -c -t 16 "$w/m.smt2" > "$w/cover.txt" 2>&1; grep -E 'Reached|Unreached|Status' "$w/cover.txt" | sed "s/^/$1 /"; return; fi
  yosys-smtbmc --noprogress -s $S -t $T --dump-vcd "$w/base.vcd" "$w/m.smt2" > "$w/base.txt" 2>&1; local b=$(grep -oE 'Status: \w+' "$w/base.txt" | tail -1)
  yosys-smtbmc --noprogress -s $S -i -t $5 --dump-vcd "$w/ind.vcd" "$w/m.smt2" > "$w/ind.txt" 2>&1; local i=$(grep -oE 'Status: \w+' "$w/ind.txt" | tail -1)
  [ "$b $i" = "Status: PASSED Status: PASSED" ] && { echo "$1: PROVED (k=$5)"; return 0; }
  grep -h 'Assert failed' "$w/base.txt" "$w/ind.txt" | sort -u | head -6; echo "$1: NOT PROVED (base ${b#Status: }, induction ${i#Status: }, k=$5)"; return 1
}
for n in 2 3 4; do part bus$n mist_ep3_bus "$W/mist_ep3_bus.sv" "-G NH=$n" 2 || e=1; done
C="$W/mist_es_pkg.sv"; for m in alu branch csr decode immgen pmp rvc; do C="$C $W/mist_es_$m.sv"; done
part hart mist_es_core "$C $W/cells.sv $W/mist_es_core.sv" "-G SMP=1 -G ATOMIC=1" 2 || e=1
exit $e
