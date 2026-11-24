#!/usr/bin/env bash
# ============================================================================
# run_isa.sh — build & run the OFFICIAL riscv-tests ISA suites on MIST-EP3 under Verilator.
#
#   ./run_isa.sh                 # rv32ui + rv32um + rv32ua
#   ./run_isa.sh rv32um          # one or more suites
#
# The tests come from third_party/riscv-tests (upstream sources, unmodified).
# isa/riscv_test.h is MIST-EP3's own bare-metal environment for them and isa/link.ld
# lays each image out contiguously at 0x8000_0000; tb/tb_mist_ep3_isa.sv loads that
# image into both memories of a single-hart mist_ep3_soc and watches tohost.
#
# Prints one line per test (PASS / FAIL / SKIP), a total, and exits non-zero if
# any test fails, fails to build, or if no test ran at all.
# ============================================================================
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

RT=third_party/riscv-tests
BUILD=build/isa
MARCH="${MARCH:-rv32ima}"
MEM_BYTES=32768                     # IMEM/DRAM size in tb_mist_ep3_isa.sv
DIRS="${*:-rv32ui rv32um rv32ua}"
mkdir -p "$BUILD" sim build/test-logs

# ---------------------------------------------------------------------------
# Tests that cannot run on this core/SoC.  They are reported as SKIP with the
# reason — never silently dropped.
# ---------------------------------------------------------------------------
skip_reason() {
  case "$1" in
    fence_i) echo "self-modifying code (Zifencei): mist_ep3_soc's IMEM fetch port is read-only, so a store cannot change the instruction stream" ;;
    *)       echo "" ;;
  esac
}

echo "Building MIST-EP3 ISA testbench (single-hart mist_ep3_soc)..."
if [ ! -x sim/Vtb_mist_ep3_isa ] || [ "$G/three_sipp_esr_pkg.sv" -nt sim/Vtb_mist_ep3_isa ] || [ rtl/mist_ep3_core.sv -nt sim/Vtb_mist_ep3_isa ] || [ rtl/mist_ep3_soc.sv -nt sim/Vtb_mist_ep3_isa ] || [ tb/tb_mist_ep3_isa.sv -nt sim/Vtb_mist_ep3_isa ]; then
  if ! "$VERILATOR" --binary --timing -Wno-fatal -I"$G" -Irtl \
        "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
        "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
        rtl/mist_ep3_core.sv rtl/mist_ep3_soc.sv tb/tb_mist_ep3_isa.sv -o ../sim/Vtb_mist_ep3_isa > "$BUILD/verilator.log" 2>&1; then
    cat "$BUILD/verilator.log" || true
    echo "ERROR: verilator could not build sim/Vtb_mist_ep3_isa"
    exit 1
  fi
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
    "$PYTHON" shared/sw/bin2hex.py "$BUILD/$name.bin" "$BUILD/$name.hex" > /dev/null
    out=$(./sim/Vtb_mist_ep3_isa "+HEX=$(pwd)/$BUILD/$name.hex" 2>&1)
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
echo "riscv-tests on MIST-EP3: $pass passed, $fail failed, $skip skipped of $((pass+fail+skip))"
if [ -n "$failed" ]; then echo "failing:$failed"; exit 1; fi
if [ "$pass" -eq 0 ]; then echo "ERROR: no test ran"; exit 1; fi
exit 0
