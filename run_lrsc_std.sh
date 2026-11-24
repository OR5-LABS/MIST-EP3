#!/usr/bin/env bash
# run_lrsc_std.sh — build & run the 4-hart STANDARD RV32A (lr.w/sc.w) stress.
#
# mist_ep3_smp4.S exercises the custom MLR/MSC pair, whose reservations live in
# mist_ep3_soc.  This script exercises the standard RV32A lr.w/sc.w pair, which
# mist_ep3_core implements itself over the ordinary data bus, across four harts on
# one shared counter (programs/mist_ep3_lrsc_std.S) — the cross-hart invalidation
# case.  Runs on the existing 4-hart tb (tb_mist_ep3_smp4.sv); PASS needs the final
# counter to be exactly 4*ITERS.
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

set -e
"$GCC" -march=rv32ima -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/mist_ep3_lrsc_std.S -o programs/build/mist_ep3_lrsc_std.elf
"$OBJCOPY" -O binary -j .text programs/build/mist_ep3_lrsc_std.elf programs/build/mist_ep3_lrsc_std.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/mist_ep3_lrsc_std.bin programs/build/mist_ep3_lrsc_std.hex
set +e

echo "Building MIST-EP3 SoC (4-hart) for the standard-atomics stress..."
if [ ! -x sim/Vtb_mist_ep3_smp4 ] || [ "$G/three_sipp_esr_pkg.sv" -nt sim/Vtb_mist_ep3_smp4 ] || [ rtl/mist_ep3_core.sv -nt sim/Vtb_mist_ep3_smp4 ] || [ rtl/mist_ep3_soc.sv -nt sim/Vtb_mist_ep3_smp4 ] || [ tb/tb_mist_ep3_smp4.sv -nt sim/Vtb_mist_ep3_smp4 ]; then
  if ! "$VERILATOR" --binary --timing -Wno-fatal -I"$G" -Irtl \
        "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
        "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
        rtl/mist_ep3_core.sv rtl/mist_ep3_soc.sv tb/tb_mist_ep3_smp4.sv -o ../sim/Vtb_mist_ep3_smp4 > build/test-logs/lrsc_std.verilator.log 2>&1; then
    cat build/test-logs/lrsc_std.verilator.log || true
    echo "ERROR: verilator could not build sim/Vtb_mist_ep3_smp4"; exit 1
  fi
fi

echo "Running MIST-EP3 4-hart standard lr.w/sc.w stress..."
out=$(./sim/Vtb_mist_ep3_smp4 "+IMEM=$(pwd)/programs/build/mist_ep3_lrsc_std.hex" 2>&1)
echo "$out"
echo "$out" | grep -qa "\[TB\] PASS" || { echo "ERROR: no passing verdict from tb_mist_ep3_smp4"; exit 1; }
echo "$out" | grep -qaE "\[TB\] (FAIL|TIMEOUT)|ERROR" && { echo "ERROR: testbench reported a problem"; exit 1; }
exit 0
