#!/usr/bin/env bash
# run_lrsc_std.sh — build & run the 4-hart STANDARD RV32A (lr.w/sc.w) stress.
#
# meru_smp4.S exercises the custom MLR/MSC pair, whose reservations live in
# meru_soc.  This script exercises the standard RV32A lr.w/sc.w pair, which
# meru_core implements itself over the ordinary data bus, across four harts on
# one shared counter (programs/meru_lrsc_std.S) — the cross-hart invalidation
# case.  Runs on the existing 4-hart tb (tb_meru_smp4.sv); PASS needs the final
# counter to be exactly 4*ITERS.
set -uo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build build/test-logs

set -e
"$GCC" -march=rv32ima_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/meru_lrsc_std.S -o programs/build/meru_lrsc_std.elf
"$OBJCOPY" -O binary -j .text programs/build/meru_lrsc_std.elf programs/build/meru_lrsc_std.bin
python shared/sw/bin2hex.py programs/build/meru_lrsc_std.bin programs/build/meru_lrsc_std.hex
set +e

echo "Building Meru SoC (4-hart) for the standard-atomics stress..."
if ! "$IVL" -g2012 -I "$G" -I rtl -o sim/tb_meru_smp4_std \
      "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
      "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
      rtl/meru_core.sv rtl/meru_soc.sv tb/tb_meru_smp4.sv > build/test-logs/lrsc_std.ivl.log 2>&1; then
  grep -viE "sorry|warning" build/test-logs/lrsc_std.ivl.log || true
  echo "ERROR: iverilog could not build sim/tb_meru_smp4_std"; exit 1
fi

echo "Running Meru 4-hart standard lr.w/sc.w stress..."
out=$("$VVP" sim/tb_meru_smp4_std "+IMEM=$(pwd)/programs/build/meru_lrsc_std.hex" 2>&1)
echo "$out"
echo "$out" | grep -qa "\[TB\] PASS" || { echo "ERROR: no passing verdict from tb_meru_smp4"; exit 1; }
echo "$out" | grep -qaE "\[TB\] (FAIL|TIMEOUT)|ERROR" && { echo "ERROR: testbench reported a problem"; exit 1; }
exit 0
