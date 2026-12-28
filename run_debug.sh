#!/usr/bin/env bash
# run_debug.sh — build & run the RISC-V Debug-Module testbench for MIST-EP3.
#   ./run_debug.sh          # main self-check (expect  DEBUG: PASS)
#   ./run_debug.sh neg      # negative control  (expect DEBUG: FAIL)
#
# The testbench ends with $finish and so exits 0 either way; this script reads
# the run's output and exits non-zero unless the expected verdict is present.
# In `neg` mode the expected verdict is DEBUG: FAIL — the deliberate negative
# control passes only when the check it breaks is actually caught.
set -euo pipefail
cd "$(dirname "$0")"
VERILATOR="${VERILATOR:-verilator}"; source rtl/files.sh
mkdir -p sim

$VERILATOR --binary --timing -j 2 -fno-life -Wno-fatal -Wno-lint -I$K --top-module tb_mist_ep3_debug --Mdir sim/debug_obj -o ../tb_mist_ep3_debug \
  $F verif/tb/one_hart.sv tb/tb_mist_ep3_debug.sv > sim/debug_build.log 2>&1 || { tail -20 sim/debug_build.log; exit 1; }

if [[ "${1:-}" == "neg" ]]; then
  echo "== NEGATIVE CONTROL (expect DEBUG: FAIL) =="
  want='^DEBUG: FAIL'; bad='^DEBUG: PASS'; label="debug negative control"
  args=(./sim/tb_mist_ep3_debug +NEG=1)
else
  echo "== Debug-Module self-check (expect DEBUG: PASS) =="
  want='^DEBUG: PASS'; bad='^DEBUG: FAIL'; label="debug self-check"
  args=(./sim/tb_mist_ep3_debug)
fi

set +e
out="$("${args[@]}" 2>&1)"; rc=$?
set -e
printf '%s\n' "$out"
if [ "$rc" -ne 0 ]; then
  echo "ERROR: $label: simulator exited $rc"; exit 1
fi
if ! printf '%s\n' "$out" | grep -qE "$want"; then
  echo "ERROR: $label: expected verdict /$want/ not found in the run output"; exit 1
fi
if printf '%s\n' "$out" | grep -qE "$bad"; then
  echo "ERROR: $label: the run reported a verdict matching /$bad/"; exit 1
fi
