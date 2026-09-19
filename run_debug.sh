#!/usr/bin/env bash
# run_debug.sh — build & run the Meru Debug-Module testbench (tb_meru_debug.sv)
# under Icarus Verilog, with -DRISCV_DEBUG so the parallel-DMI debug logic in
# meru_core.sv is enabled.  Instantiates meru_core directly (no SoC) and drives
# haltreq / abstract GPR read+write / resumereq.  Prints DEBUG: PASS or FAIL.
set -uo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
mkdir -p sim

echo "Building Meru Debug-Module tb (-DRISCV_DEBUG)..."
"$IVL" -g2012 -DRISCV_DEBUG -I "$G" -I rtl -o sim/tb_meru_debug \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/meru_core.sv tb/tb_meru_debug.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Meru Debug-Module tb..."
"$VVP" sim/tb_meru_debug
