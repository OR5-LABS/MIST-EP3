#!/usr/bin/env bash
# build_rvfi.sh — build & run the Meru single-channel RVFI checker.
#   bash build_rvfi.sh        positive run + the negative control
#   bash build_rvfi.sh neg    the negative control only
# Compiles a directed single-hart program (meru_rvfi.S), builds tb_meru_rvfi
# against meru_core + shared leaf cells, and runs the riscv-formal invariant
# checks.  Prints "RVFI: PASS" on success.
#
# The negative control deliberately skips one rvfi_order tick (+NEG=1) and the
# checker MUST catch it: that run is expected to print "RVFI: FAIL", and this
# script fails if it does not.  So a passing exit means both that the checks
# hold and that they are load-bearing.
set -uo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build build/test-logs

# compile the directed RVFI program (.text.init at IMEM 0 via the shared link.ld)
set -e
"$GCC" -march=rv32imc_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/meru_rvfi.S -o programs/build/meru_rvfi.elf
"$OBJCOPY" -O binary -j .text programs/build/meru_rvfi.elf programs/build/meru_rvfi.bin
python shared/sw/bin2hex.py programs/build/meru_rvfi.bin programs/build/meru_rvfi.hex
set +e

echo "Building Meru RVFI tb..."
if ! "$IVL" -g2012 -I "$G" -I rtl -o sim/tb_meru_rvfi \
      "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
      "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
      rtl/meru_core.sv tb/tb_meru_rvfi.sv > build/test-logs/meru_rvfi.ivl.log 2>&1; then
  grep -viE "sorry|warning" build/test-logs/meru_rvfi.ivl.log || true
  echo "ERROR: iverilog could not build sim/tb_meru_rvfi"; exit 1
fi

HEX="$(pwd)/programs/build/meru_rvfi.hex"

run_positive() {
  echo "Running Meru RVFI checker..."
  out=$("$VVP" sim/tb_meru_rvfi "+IMEM=$HEX" 2>&1); rc=$?
  echo "$out"
  [ "$rc" -eq 0 ] || { echo "ERROR: vvp exited with status $rc"; return 1; }
  if echo "$out" | grep -qa "RVFI: FAIL"; then
    echo "ERROR: the RVFI checker reported a violation"; return 1; fi
  echo "$out" | grep -qa "RVFI: PASS" || {
    echo "ERROR: the RVFI checker printed no passing verdict"; return 1; }
  return 0
}

run_negative() {
  echo "Running NEGATIVE CONTROL (the checker is expected to catch the seeded error)..."
  out=$("$VVP" sim/tb_meru_rvfi "+IMEM=$HEX" +NEG=1 2>&1); rc=$?
  echo "$out"
  [ "$rc" -eq 0 ] || { echo "ERROR: vvp exited with status $rc"; return 1; }
  if echo "$out" | grep -qa "RVFI: PASS"; then
    echo "ERROR: the negative control was not caught by the RVFI checker"; return 1; fi
  echo "$out" | grep -qa "RVFI: FAIL" || {
    echo "ERROR: the negative control produced no verdict"; return 1; }
  echo "negative control behaved as designed (the seeded error was caught)"
  return 0
}

if [ "${1:-}" = "neg" ]; then
  run_negative || exit 1
else
  run_positive || exit 1
  run_negative || exit 1
fi
exit 0
