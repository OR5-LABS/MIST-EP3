#!/usr/bin/env bash
# Build & run the Meru 4-HART LR/SC atomic-increment stress under Verilator.
# Exits non-zero if the build fails or the testbench does not report PASS.
set -uo pipefail
cd "$(dirname "$0")"
G=shared/gandiva/rtl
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
"$GCC" -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/meru_smp4.S -o programs/build/meru_smp4.elf
"$OBJCOPY" -O binary -j .text programs/build/meru_smp4.elf programs/build/meru_smp4.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/meru_smp4.bin programs/build/meru_smp4.hex
set +e

echo "Building Meru SoC (4-hart, generic RR arbiter + per-hart LR/SC)..."
if [ ! -x sim/Vtb_meru_smp4 ] || [ "$G/gandiva_pkg.sv" -nt sim/Vtb_meru_smp4 ] || [ rtl/meru_core.sv -nt sim/Vtb_meru_smp4 ] || [ rtl/meru_soc.sv -nt sim/Vtb_meru_smp4 ] || [ tb/tb_meru_smp4.sv -nt sim/Vtb_meru_smp4 ]; then
  if ! "$VERILATOR" --binary --timing -Wno-fatal -I"$G" -Irtl \
        "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
        "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
        rtl/meru_core.sv rtl/meru_soc.sv tb/tb_meru_smp4.sv -o ../sim/Vtb_meru_smp4 > build/test-logs/meru_smp4.verilator.log 2>&1; then
    cat build/test-logs/meru_smp4.verilator.log || true
    echo "ERROR: verilator could not build sim/Vtb_meru_smp4"; exit 1
  fi
fi

echo "Running Meru 4-hart LR/SC stress..."
out=$(./sim/Vtb_meru_smp4 "+IMEM=$(pwd)/programs/build/meru_smp4.hex" 2>&1); rc=$?
echo "$out"
[ "$rc" -eq 0 ] || { echo "ERROR: simulator exited with status $rc"; exit 1; }
if echo "$out" | grep -qaE "\[TB\] (FAIL|TIMEOUT)|^ERROR"; then
  echo "ERROR: the 4-hart stress testbench reported a problem"; exit 1
fi
echo "$out" | grep -qa "\[TB\] PASS" || {
  echo "ERROR: the 4-hart stress testbench printed no passing verdict"; exit 1; }
exit 0
