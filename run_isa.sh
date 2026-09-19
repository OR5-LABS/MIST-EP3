#!/usr/bin/env bash
# ============================================================================
# run_isa.sh — build & run the OFFICIAL riscv-tests ISA suites on Meru.
#
#   ./run_isa.sh                 # rv32ui + rv32um + rv32ua
#   ./run_isa.sh rv32um          # one or more suites
#
# The tests come from third_party/riscv-tests (upstream sources, unmodified).
# isa/riscv_test.h is Meru's own bare-metal environment for them and isa/link.ld
# lays each image out contiguously at 0x8000_0000; tb/tb_meru_isa.sv loads that
# image into both memories of a single-hart meru_soc and watches tohost.
#
# Prints one line per test (PASS / FAIL / SKIP), a total, and exits non-zero if
# any test fails, fails to build, or if no test ran at all.
# ============================================================================
set -uo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
RT=third_party/riscv-tests
BUILD=build/isa
MARCH="${MARCH:-rv32ima_zicsr}"
MEM_BYTES=32768                     # IMEM/DRAM size in tb_meru_isa.sv
DIRS="${*:-rv32ui rv32um rv32ua}"
mkdir -p "$BUILD" sim

# ---------------------------------------------------------------------------
# Tests that cannot run on this core/SoC.  They are reported as SKIP with the
# reason — never silently dropped.
# ---------------------------------------------------------------------------
skip_reason() {
  case "$1" in
    fence_i) echo "self-modifying code (Zifencei): meru_soc's IMEM fetch port is read-only, so a store cannot change the instruction stream" ;;
    *)       echo "" ;;
  esac
}

echo "Building Meru ISA testbench (single-hart meru_soc)..."
if ! "$IVL" -g2012 -I "$G" -I rtl -o sim/tb_meru_isa \
      "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
      "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
      rtl/meru_core.sv rtl/meru_soc.sv tb/tb_meru_isa.sv > "$BUILD/iverilog.log" 2>&1; then
  grep -viE "sorry|warning" "$BUILD/iverilog.log" || true
  echo "ERROR: iverilog could not build sim/tb_meru_isa"
  exit 1
fi

pass=0; fail=0; skip=0; failed=""
for d in $DIRS; do
  for src in "$RT/isa/$d"/*.S; do
    [ -f "$src" ] || continue
    t=$(basename "$src" .S)
    name="$d-$t"
    reason=$(skip_reason "$t")
    if [ -n "$reason" ]; then
      printf '  %-18s SKIP  (%s)\n' "$name" "$reason"; skip=$((skip+1)); continue
    fi
    if ! "$GCC" -march="$MARCH" -mabi=ilp32 -nostdlib -nostartfiles -static -fno-pic \
          -Wl,--no-relax -I isa -I "$RT/isa/macros/scalar" -T isa/link.ld \
          "$src" -o "$BUILD/$name.elf" > "$BUILD/$name.cc.log" 2>&1; then
      printf '  %-18s FAIL  (build error, see %s)\n' "$name" "$BUILD/$name.cc.log"
      fail=$((fail+1)); failed="$failed $name(build)"; continue
    fi
    "$OBJCOPY" -O binary "$BUILD/$name.elf" "$BUILD/$name.bin"
    sz=$(wc -c < "$BUILD/$name.bin")
    if [ "$sz" -gt "$MEM_BYTES" ]; then
      printf '  %-18s FAIL  (image %s bytes > %s bytes of memory)\n' "$name" "$sz" "$MEM_BYTES"
      fail=$((fail+1)); failed="$failed $name(size)"; continue
    fi
    python shared/sw/bin2hex.py "$BUILD/$name.bin" "$BUILD/$name.hex" > /dev/null
    out=$("$VVP" sim/tb_meru_isa "+HEX=$(pwd)/$BUILD/$name.hex" 2>&1)
    echo "$out" > "$BUILD/$name.log"
    res=$(echo "$out" | grep -a "RESULT:" | head -1)
    if [ "$res" = "RESULT: PASS" ]; then
      printf '  %-18s PASS\n' "$name"; pass=$((pass+1))
    else
      printf '  %-18s %s\n' "$name" "${res:-no RESULT line, see $BUILD/$name.log}"
      fail=$((fail+1)); failed="$failed $name"
    fi
  done
done

echo "============================================================"
echo "riscv-tests on Meru: $pass passed, $fail failed, $skip skipped of $((pass+fail+skip))"
if [ -n "$failed" ]; then echo "failing:$failed"; exit 1; fi
if [ "$pass" -eq 0 ]; then echo "ERROR: no test ran"; exit 1; fi
exit 0
