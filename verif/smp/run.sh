#!/usr/bin/env bash
# run.sh <work dir on an executable file system> <harts> <first seed> <seeds> <instructions per hart>
# Random programs on several harts, checked against one golden memory; see check.cpp. Needs Verilator.
set -euo pipefail
W=$1 h=$2 a=$3 n=$4 N=$5; H=$(cd "$(dirname "$0")" && pwd); R=$H/../..; G=$R/shared/three_sipp_esr/rtl; mkdir -p "$W"
F=$G/three_sipp_esr_pkg.sv; for m in alu regfile muldiv immgen rvc; do F="$F $G/three_sipp_esr_$m.sv"; done
verilator --cc --exe --build -j "${J:-1}" -O3 -fno-life --noassert --public-flat-rw -CFLAGS "-O2 -w -DNH=$h" --top dut -GNH=$h -Wno-fatal -Wno-lint -I$G --Mdir "$W/obj$h" -o sim \
  $F $R/rtl/mist_ep3_core.sv $R/rtl/mist_ep3_soc.sv $H/dut.sv $H/check.cpp > "$W/build$h.log" 2>&1 || { grep -m12 rror "$W/build$h.log"; exit 1; }
"$W/obj$h/sim" $a $n $N
