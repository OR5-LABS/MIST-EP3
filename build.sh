#!/usr/bin/env bash
# Build & run the MIST-EP3 multi-core / HPC smoke under Verilator.
# Exits non-zero if the build fails or the testbench does not report PASS.
# './build.sh arch' builds the architecture-test simulator and runs the
# official riscv-arch-test suite instead (arch-sim: build only).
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

# ---- RISC-V Architecture Test (official riscv-arch-test 2.7.4) ---------------
ACTION="${1:-}"
if [[ "$ACTION" == "arch-sim" || "$ACTION" == "arch" ]]; then
  mkdir -p sim
  echo "Building MIST-EP3 (hart 0, NH=1) architecture-test simulator..."
  "$VERILATOR" --binary --timing -Wno-lint -Wno-UNOPTFLAT -Wno-fatal -j 0 \
    -I"$G" -Irtl -Itb \
    "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
    "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
    rtl/mist_ep3_core.sv rtl/mist_ep3_soc.sv \
    tb/tb_mist_ep3_arch.sv --top-module tb_mist_ep3_arch --Mdir sim -o tb_mist_ep3_arch \
    > sim/verilator_arch.log 2>&1 || { cat sim/verilator_arch.log; echo "ERROR: arch simulator build failed"; exit 1; }
  if [[ "$ACTION" == "arch" ]]; then
    echo "Running RISC-V Architecture Test suite..."
    exec "$PYTHON" arch-test/run_arch_test.py "${@:2}"
  fi
  exit 0
fi

mkdir -p sim programs/build build/test-logs

# compile the smoke (.text.init at IMEM 0 via the shared link.ld)
set -e
"$GCC" -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/mist_ep3_smoke.S -o programs/build/mist_ep3_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/mist_ep3_smoke.elf programs/build/mist_ep3_smoke.bin
"$PYTHON" shared/sw/bin2hex.py programs/build/mist_ep3_smoke.bin programs/build/mist_ep3_smoke.hex
set +e

echo "Building MIST-EP3 SoC (DISTINCT dual-hart mist_ep3_core + hardware atomic/mailbox)..."
if [ ! -x sim/Vtb_mist_ep3 ] || [ "$G/three_sipp_esr_pkg.sv" -nt sim/Vtb_mist_ep3 ] || [ rtl/mist_ep3_core.sv -nt sim/Vtb_mist_ep3 ] || [ rtl/mist_ep3_soc.sv -nt sim/Vtb_mist_ep3 ] || [ tb/tb_mist_ep3.sv -nt sim/Vtb_mist_ep3 ]; then
  if ! "$VERILATOR" --binary --timing -Wno-fatal -I"$G" -Irtl \
        "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
        "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
        rtl/mist_ep3_core.sv rtl/mist_ep3_soc.sv tb/tb_mist_ep3.sv -o ../sim/Vtb_mist_ep3 > build/test-logs/mist_ep3.verilator.log 2>&1; then
    cat build/test-logs/mist_ep3.verilator.log || true
    echo "ERROR: verilator could not build sim/Vtb_mist_ep3"; exit 1
  fi
fi

echo "Running MIST-EP3 SMP smoke..."
out=$(./sim/Vtb_mist_ep3 "+IMEM=$(pwd)/programs/build/mist_ep3_smoke.hex" 2>&1); rc=$?
echo "$out"
[ "$rc" -eq 0 ] || { echo "ERROR: simulator exited with status $rc"; exit 1; }
if echo "$out" | grep -qaE "\[TB\] (FAIL|TIMEOUT)|^ERROR"; then
  echo "ERROR: the smoke testbench reported a problem"; exit 1
fi
echo "$out" | grep -qa "\[TB\] PASS" || {
  echo "ERROR: the smoke testbench printed no passing verdict"; exit 1; }
exit 0
