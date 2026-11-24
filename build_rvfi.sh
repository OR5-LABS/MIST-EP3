#!/usr/bin/env bash
# build_rvfi.sh — build & run the MIST-EP3 single-channel RVFI checker under Verilator.
#   bash build_rvfi.sh        positive run + the negative control
#   bash build_rvfi.sh neg    the negative control only
# Compiles a directed single-hart program (mist_ep3_rvfi.S), builds tb_mist_ep3_rvfi
# against mist_ep3_core + shared leaf cells, and runs the riscv-formal invariant
# checks.  Prints "RVFI: PASS" on success.
#
# The negative control deliberately skips one rvfi_order tick (+NEG=1) and the
# checker MUST catch it: that run is expected to print "RVFI: FAIL", and this
# script fails if it does not.  So a passing exit means both that the checks
# hold and that they are load-bearing.
set -uo pipefail
cd "$(dirname "$0")"
G=shared/three_sipp_esr/rtl
VERILATOR="${VERILATOR:-verilator}"

# toolchain auto-detection
if [ -z "${RISCV_GCC:-}" ]; then
  for cand in riscv64-unknown-elf-gcc riscv-none-elf-gcc riscv64-elf-gcc riscv32-unknown-elf-gcc; do
    if command -v "$cand" >/dev/null 2>&1; then
      RISCV_GCC="$cand"
      break
    fi
  done
fi
GCC="${RISCV_GCC:-riscv-none-elf-gcc}"
PREFIX="${GCC%gcc}"
OBJCOPY="${PREFIX}objcopy"
PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"

mkdir -p sim programs/build build/test-logs

# compile the directed RVFI program (.text.init at IMEM 0 via the shared link.ld)
set -e
"$GCC" -march=rv32imc -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/mist_ep3_rvfi.S -o programs/build/mist_ep3_rvfi.elf
"$OBJCOPY" -O binary -j .text programs/build/mist_ep3_rvfi.elf programs/build/mist_ep3_rvfi.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/mist_ep3_rvfi.bin programs/build/mist_ep3_rvfi.hex
set +e

echo "Building MIST-EP3 RVFI tb..."
if [ ! -x sim/Vtb_mist_ep3_rvfi ] || [ "$G/three_sipp_esr_pkg.sv" -nt sim/Vtb_mist_ep3_rvfi ] || [ rtl/mist_ep3_core.sv -nt sim/Vtb_mist_ep3_rvfi ] || [ tb/tb_mist_ep3_rvfi.sv -nt sim/Vtb_mist_ep3_rvfi ]; then
  if ! "$VERILATOR" --binary --timing -Wno-fatal -I"$G" -Irtl \
        "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
        "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
        rtl/mist_ep3_core.sv tb/tb_mist_ep3_rvfi.sv -o ../sim/Vtb_mist_ep3_rvfi > build/test-logs/mist_ep3_rvfi.verilator.log 2>&1; then
    cat build/test-logs/mist_ep3_rvfi.verilator.log || true
    echo "ERROR: verilator could not build sim/Vtb_mist_ep3_rvfi"; exit 1
  fi
fi

HEX="$(pwd)/programs/build/mist_ep3_rvfi.hex"

run_positive() {
  echo "Running MIST-EP3 RVFI checker..."
  out=$(./sim/Vtb_mist_ep3_rvfi "+IMEM=$HEX" 2>&1); rc=$?
  echo "$out"
  [ "$rc" -eq 0 ] || { echo "ERROR: simulator exited with status $rc"; return 1; }
  if echo "$out" | grep -qa "RVFI: FAIL"; then
    echo "ERROR: the RVFI checker reported a violation"; return 1; fi
  echo "$out" | grep -qa "RVFI: PASS" || {
    echo "ERROR: the RVFI checker printed no passing verdict"; return 1; }
  return 0
}

run_negative() {
  echo "Running NEGATIVE CONTROL (the checker is expected to catch the seeded error)..."
  out=$(./sim/Vtb_mist_ep3_rvfi "+IMEM=$HEX" +NEG=1 2>&1); rc=$?
  echo "$out"
  [ "$rc" -eq 0 ] || { echo "ERROR: simulator exited with status $rc"; return 1; }
  if echo "$out" | grep -qa "RVFI: PASS"; then
    echo "ERROR: the negative control was not caught by the RVFI checker"; return 1; fi
  echo "$out" | grep -qa "RVFI: FAIL" || {
    echo "ERROR: the negative control produced no verdict"; return 1; }
  return 0
}

case "${1:-all}" in
  neg) run_negative; exit $? ;;
  all)
    run_positive || exit 1
    run_negative || exit 1
    exit 0
    ;;
  *) echo "usage: $0 [neg]"; exit 2 ;;
esac
