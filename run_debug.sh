#!/usr/bin/env bash
# run_debug.sh — build & run the MIST-EP3 Debug-Module testbench (tb_mist_ep3_debug.sv)
# under Verilator, with -DRISCV_DEBUG so the parallel-DMI debug logic in
# mist_ep3_core.sv is enabled.  Instantiates mist_ep3_core directly (no SoC) and drives
# haltreq / abstract GPR read+write / resumereq.  Prints DEBUG: PASS or FAIL.
# Exits non-zero if the build fails or the testbench does not report PASS.
set -uo pipefail
cd "$(dirname "$0")"
G=shared/three_sipp_esr/rtl
VERILATOR="${VERILATOR:-verilator}"
mkdir -p sim build/test-logs

echo "Building MIST-EP3 Debug-Module tb (-DRISCV_DEBUG)..."
if [ ! -x sim/Vtb_mist_ep3_debug ] || [ "$G/three_sipp_esr_pkg.sv" -nt sim/Vtb_mist_ep3_debug ] || [ rtl/mist_ep3_core.sv -nt sim/Vtb_mist_ep3_debug ] || [ tb/tb_mist_ep3_debug.sv -nt sim/Vtb_mist_ep3_debug ]; then
  if ! "$VERILATOR" --binary --timing -Wno-fatal -DRISCV_DEBUG -I"$G" -Irtl \
        "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
        "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
        rtl/mist_ep3_core.sv tb/tb_mist_ep3_debug.sv -o ../sim/Vtb_mist_ep3_debug > build/test-logs/mist_ep3_debug.verilator.log 2>&1; then
    cat build/test-logs/mist_ep3_debug.verilator.log || true
    echo "ERROR: verilator could not build sim/Vtb_mist_ep3_debug"; exit 1
  fi
fi

echo "Running MIST-EP3 Debug-Module tb..."
out=$(./sim/Vtb_mist_ep3_debug 2>&1); rc=$?
echo "$out"
[ "$rc" -eq 0 ] || { echo "ERROR: simulator exited with status $rc"; exit 1; }
if echo "$out" | grep -qa "DEBUG: FAIL"; then
  echo "ERROR: the debug-module testbench reported a problem"; exit 1
fi
echo "$out" | grep -qa "DEBUG: PASS" || {
  echo "ERROR: the debug-module testbench printed no passing verdict"; exit 1; }
exit 0
