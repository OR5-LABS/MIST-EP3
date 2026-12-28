#!/usr/bin/env bash
# run_negative.sh — negative controls: something is broken on purpose, and the test must notice. Fails if one is not noticed.
set -uo pipefail
cd "$(dirname "$0")"; st=0; mkdir -p sim
control(){ local l=$1; shift; echo "== negative control: $l =="; if "$@"; then echo "  caught as designed"; else echo "  ERROR: not caught: $l"; st=1; fi; }
# the debugger does not write the register that the program stores
control "debug port" bash run_debug.sh neg
# copies of the RTL with one bug, two harts, random programs
broken(){   # file, text, replacement
  local d=sim/broken; rm -rf $d; mkdir -p $d; cp -r rtl shared verif $d/
  python3 -c 'import sys
p,a,b=sys.argv[1:]; s=open(p).read(); assert s.count(a)==1; open(p,"w").write(s.replace(a,b))' "$d/$1" "$2" "$3" || return 1
  local o; o=$(bash $d/verif/smp/run.sh sim/broken_obj 2 1 20 2000 2>&1 | head -1); echo "$o"
  if grep -q '^DIFFERENCE' <<< "$o"; then echo "  SMP check: FAIL (expected)"; else return 1; fi
}
control "atomics without sole use of the memory" broken shared/mist_es/rtl/mist_es_core.sv "wire own = !SMP || bus_own;" "wire own = 1'b1;"
control "writes of the other hart are not announced" broken rtl/mist_ep3_core.sv ".snoop_we(dmem_we && !dmem_hart[h])" ".snoop_we(1'b0)"
[ $st = 0 ] && echo "NEGATIVE CONTROLS: all caught"; exit $st
