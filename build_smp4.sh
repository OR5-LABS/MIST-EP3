#!/usr/bin/env bash
# Build & run the Meru 4-HART LR/SC atomic-increment stress under Icarus Verilog.
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/meru_smp4.S -o programs/build/meru_smp4.elf
"$OBJCOPY" -O binary -j .text programs/build/meru_smp4.elf programs/build/meru_smp4.bin
python shared/sw/bin2hex.py programs/build/meru_smp4.bin programs/build/meru_smp4.hex

echo "Building Meru SoC (4-hart, generic RR arbiter + per-hart LR/SC)..."
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_meru_smp4 \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/meru_core.sv rtl/meru_soc.sv tb/tb_meru_smp4.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Meru 4-hart LR/SC stress..."
"$VVP" sim/tb_meru_smp4 +IMEM="$(pwd)/programs/build/meru_smp4.hex"
