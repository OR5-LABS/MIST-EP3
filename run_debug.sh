#!/usr/bin/env bash
# run_debug.sh — build & run the Meru Debug-Module testbench (tb_meru_debug.sv)
# under Icarus Verilog, with -DRISCV_DEBUG so the parallel-DMI debug logic in
# meru_core.sv is enabled.  Instantiates meru_core directly (no SoC) and drives
# haltreq / abstract GPR read+write / resumereq.  Prints DEBUG: PASS or FAIL.
# Exits non-zero if the build fails or the testbench does not report PASS.
set -uo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
mkdir -p sim build/test-logs

echo "Building Meru Debug-Module tb (-DRISCV_DEBUG)..."
if ! "$IVL" -g2012 -DRISCV_DEBUG -I "$G" -I rtl -o sim/tb_meru_debug \
      "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
      "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
      rtl/meru_core.sv tb/tb_meru_debug.sv > build/test-logs/meru_debug.ivl.log 2>&1; then
  grep -viE "sorry|warning" build/test-logs/meru_debug.ivl.log || true
  echo "ERROR: iverilog could not build sim/tb_meru_debug"; exit 1
fi

echo "Running Meru Debug-Module tb..."
out=$("$VVP" sim/tb_meru_debug 2>&1); rc=$?
echo "$out"
[ "$rc" -eq 0 ] || { echo "ERROR: vvp exited with status $rc"; exit 1; }
if echo "$out" | grep -qa "DEBUG: FAIL"; then
  echo "ERROR: the debug-module testbench reported a problem"; exit 1
fi
echo "$out" | grep -qa "DEBUG: PASS" || {
  echo "ERROR: the debug-module testbench printed no passing verdict"; exit 1; }
exit 0
