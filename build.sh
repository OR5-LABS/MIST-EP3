#!/usr/bin/env bash
# build.sh — build and run MIST-EP3 in Verilator: directed programs on 2 and 4 harts.
#   ./build.sh [sim]     ./build.sh clean
set -euo pipefail
cd "$(dirname "$0")"
[[ "${1:-sim}" == clean ]] && { rm -rf sim programs/build obj_dir; echo "Cleaned."; exit 0; }
source rtl/files.sh; mkdir -p sim programs/build
PRE=""; for p in ${RISCV_TC:+"$RISCV_TC/riscv-none-elf-"} riscv-none-elf- riscv64-unknown-elf- riscv64-elf- riscv32-unknown-elf-; do command -v "${p}gcc" > /dev/null && { PRE=$p; break; }; done
[ -n "$PRE" ] || { echo "ERROR: RISC-V GCC not found."; exit 1; }
for t in tb_mist_ep3 tb_mist_ep3_smp4; do
  ${VERILATOR:-verilator} --binary --timing -j 2 -fno-life -Wno-fatal -Wno-lint -I$K --top-module $t --Mdir sim/$t $F rtl/mist_ep3_soc.sv tb/$t.sv > sim/$t.log 2>&1 || { tail -20 sim/$t.log; exit 1; }
done
st=0
run(){   # program, testbench
  "${PRE}gcc" -march=rv32ima_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax -Wl,-Ttext=0 programs/mist_ep3_$1.S -o programs/build/$1.elf
  "${PRE}objcopy" -O binary -j .text programs/build/$1.elf programs/build/$1.bin; python3 shared/sw/bin2hex.py programs/build/$1.bin programs/build/$1.hex > /dev/null
  echo "== $1 =="; sim/$2/V$2 +IMEM=programs/build/$1.hex | grep '^\[TB\]' | tee sim/$1.txt; grep -q '^\[TB\] PASS' sim/$1.txt || st=1
}
run smoke tb_mist_ep3; run smp4 tb_mist_ep3_smp4; run lrsc_std tb_mist_ep3_smp4; run rules tb_mist_ep3_smp4
exit $st
