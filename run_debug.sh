#!/usr/bin/env bash
# run_debug.sh — build & run the Meru Debug-Module testbench (tb_meru_debug.sv)
# under Verilator, with -DRISCV_DEBUG so the parallel-DMI debug logic in
# meru_core.sv is enabled.  Instantiates meru_core directly (no SoC) and drives
# haltreq / abstract GPR read+write / resumereq.  Prints DEBUG: PASS or FAIL.
# Exits non-zero if the build fails or the testbench does not report PASS.
set -uo pipefail
cd "$(dirname "$0")"
G=shared/gandiva/rtl
VERILATOR="${VERILATOR:-verilator}"
mkdir -p sim build/test-logs

echo "Building Meru Debug-Module tb (-DRISCV_DEBUG)..."
if [ ! -x sim/Vtb_meru_debug ] || [ "$G/gandiva_pkg.sv" -nt sim/Vtb_meru_debug ] || [ rtl/meru_core.sv -nt sim/Vtb_meru_debug ] || [ tb/tb_meru_debug.sv -nt sim/Vtb_meru_debug ]; then
  if ! "$VERILATOR" --binary --timing -Wno-fatal -DRISCV_DEBUG -I"$G" -Irtl \
        "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
        "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
        rtl/meru_core.sv tb/tb_meru_debug.sv -o ../sim/Vtb_meru_debug > build/test-logs/meru_debug.verilator.log 2>&1; then
    cat build/test-logs/meru_debug.verilator.log || true
    echo "ERROR: verilator could not build sim/Vtb_meru_debug"; exit 1
  fi
fi

echo "Running Meru Debug-Module tb..."
out=$(./sim/Vtb_meru_debug 2>&1); rc=$?
echo "$out"
[ "$rc" -eq 0 ] || { echo "ERROR: simulator exited with status $rc"; exit 1; }
if echo "$out" | grep -qa "DEBUG: FAIL"; then
  echo "ERROR: the debug-module testbench reported a problem"; exit 1
fi
echo "$out" | grep -qa "DEBUG: PASS" || {
  echo "ERROR: the debug-module testbench printed no passing verdict"; exit 1; }
exit 0
