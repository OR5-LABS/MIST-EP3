#!/usr/bin/env bash
# Build & run the Meru multi-core / HPC smoke under Icarus Verilog.
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

# compile the smoke (.text.init at IMEM 0 via the shared link.ld)
"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/meru_smoke.S -o programs/build/meru_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/meru_smoke.elf programs/build/meru_smoke.bin
python shared/sw/bin2hex.py programs/build/meru_smoke.bin programs/build/meru_smoke.hex

echo "Building Meru SoC (DISTINCT dual-hart meru_core + hardware atomic/mailbox)..."
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_meru \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/meru_core.sv rtl/meru_soc.sv tb/tb_meru.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Meru SMP smoke..."
"$VVP" sim/tb_meru +IMEM="$(pwd)/programs/build/meru_smoke.hex"
