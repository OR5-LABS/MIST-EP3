#!/usr/bin/env bash
# Build & run the Meru multi-core / HPC smoke under Icarus Verilog.
# Exits non-zero if the build fails or the testbench does not report PASS.
set -uo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build build/test-logs

# compile the smoke (.text.init at IMEM 0 via the shared link.ld)
set -e
"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/meru_smoke.S -o programs/build/meru_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/meru_smoke.elf programs/build/meru_smoke.bin
python shared/sw/bin2hex.py programs/build/meru_smoke.bin programs/build/meru_smoke.hex
set +e

echo "Building Meru SoC (DISTINCT dual-hart meru_core + hardware atomic/mailbox)..."
if ! "$IVL" -g2012 -I "$G" -I rtl -o sim/tb_meru \
      "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
      "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
      rtl/meru_core.sv rtl/meru_soc.sv tb/tb_meru.sv > build/test-logs/meru.ivl.log 2>&1; then
  grep -viE "sorry|warning" build/test-logs/meru.ivl.log || true
  echo "ERROR: iverilog could not build sim/tb_meru"; exit 1
fi

echo "Running Meru SMP smoke..."
out=$("$VVP" sim/tb_meru "+IMEM=$(pwd)/programs/build/meru_smoke.hex" 2>&1); rc=$?
echo "$out"
[ "$rc" -eq 0 ] || { echo "ERROR: vvp exited with status $rc"; exit 1; }
if echo "$out" | grep -qaE "\[TB\] (FAIL|TIMEOUT)|^ERROR"; then
  echo "ERROR: the smoke testbench reported a problem"; exit 1
fi
echo "$out" | grep -qa "\[TB\] PASS" || {
  echo "ERROR: the smoke testbench printed no passing verdict"; exit 1; }
exit 0
