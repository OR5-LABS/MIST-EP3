#!/usr/bin/env bash
# Build & run the Meru 4-HART LR/SC atomic-increment stress under Icarus Verilog.
# Exits non-zero if the build fails or the testbench does not report PASS.
set -uo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build build/test-logs

set -e
"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/meru_smp4.S -o programs/build/meru_smp4.elf
"$OBJCOPY" -O binary -j .text programs/build/meru_smp4.elf programs/build/meru_smp4.bin
python shared/sw/bin2hex.py programs/build/meru_smp4.bin programs/build/meru_smp4.hex
set +e

echo "Building Meru SoC (4-hart, generic RR arbiter + per-hart LR/SC)..."
if ! "$IVL" -g2012 -I "$G" -I rtl -o sim/tb_meru_smp4 \
      "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
      "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
      rtl/meru_core.sv rtl/meru_soc.sv tb/tb_meru_smp4.sv > build/test-logs/meru_smp4.ivl.log 2>&1; then
  grep -viE "sorry|warning" build/test-logs/meru_smp4.ivl.log || true
  echo "ERROR: iverilog could not build sim/tb_meru_smp4"; exit 1
fi

echo "Running Meru 4-hart LR/SC stress..."
out=$("$VVP" sim/tb_meru_smp4 "+IMEM=$(pwd)/programs/build/meru_smp4.hex" 2>&1); rc=$?
echo "$out"
[ "$rc" -eq 0 ] || { echo "ERROR: vvp exited with status $rc"; exit 1; }
if echo "$out" | grep -qaE "\[TB\] (FAIL|TIMEOUT)|^ERROR"; then
  echo "ERROR: the 4-hart stress testbench reported a problem"; exit 1
fi
echo "$out" | grep -qa "\[TB\] PASS" || {
  echo "ERROR: the 4-hart stress testbench printed no passing verdict"; exit 1; }
exit 0
