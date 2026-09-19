#!/usr/bin/env bash
# build_rvfi.sh — build & run the Meru single-channel RVFI checker.
#   bash build_rvfi.sh
# Compiles a directed single-hart program (meru_rvfi.S), builds tb_meru_rvfi
# against meru_core + shared leaf cells, and runs the riscv-formal invariant
# checks.  Prints "RVFI: PASS" on success.
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

# compile the directed RVFI program (.text.init at IMEM 0 via the shared link.ld)
"$GCC" -march=rv32imc_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/meru_rvfi.S -o programs/build/meru_rvfi.elf
"$OBJCOPY" -O binary -j .text programs/build/meru_rvfi.elf programs/build/meru_rvfi.bin
python shared/sw/bin2hex.py programs/build/meru_rvfi.bin programs/build/meru_rvfi.hex

echo "Building Meru RVFI tb..."
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_meru_rvfi \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/meru_core.sv tb/tb_meru_rvfi.sv 2>&1 | grep -viE "sorry|warning" || true

NEGARG=""
if [ "${1:-}" = "neg" ]; then NEGARG="+NEG=1"; echo "Running NEGATIVE CONTROL (expect RVFI: FAIL)..."
else echo "Running Meru RVFI checker..."; fi
"$VVP" sim/tb_meru_rvfi +IMEM="$(pwd)/programs/build/meru_rvfi.hex" $NEGARG
