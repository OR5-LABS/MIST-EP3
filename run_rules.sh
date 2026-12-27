#!/usr/bin/env bash
# run_rules.sh - 4 harts: atomics under contention and the rules of hart and SoC (programs/mist_ep3_rules.S),
# and the fault report of every hart (programs/mist_ep3_fault.S against mist_ep3_fault.expected).
set -uo pipefail
cd "$(dirname "$0")"
G=shared/three_sipp_esr/rtl; mkdir -p sim programs/build
PRE=""; for p in ${RISCV_TC:+"$RISCV_TC/riscv-none-elf-"} ${RISCV_GCC:+"${RISCV_GCC%gcc}"} riscv-none-elf- riscv64-unknown-elf- riscv64-elf- riscv32-unknown-elf-; do command -v "${p}gcc" > /dev/null && { PRE=$p; break; }; done
[ -n "$PRE" ] || { echo "ERROR: RISC-V GCC not found."; exit 1; }
"${VERILATOR:-verilator}" --binary --timing -j 2 -Wno-fatal -Wno-lint --top-module tb_mist_ep3_smp4 -I"$G" -Irtl "$G"/three_sipp_esr_{pkg,alu,regfile,muldiv,immgen,rvc}.sv \
  rtl/mist_ep3_core.sv rtl/mist_ep3_soc.sv tb/tb_mist_ep3_smp4.sv --Mdir sim/rules > sim/rules.log 2>&1 || { tail -20 sim/rules.log; exit 1; }
for t in rules fault; do
  "${PRE}gcc" -march=rv32ima_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax -Wl,-Ttext=0 programs/mist_ep3_$t.S -o programs/build/$t.elf &&
  "${PRE}objcopy" -O binary -j .text programs/build/$t.elf programs/build/$t.bin && python3 sw/bin2hex.py programs/build/$t.bin programs/build/$t.hex > /dev/null || exit 1
done
st=0
sim/rules/Vtb_mist_ep3_smp4 "+IMEM=programs/build/rules.hex" | grep '^\[TB\]' | tee sim/rules.txt; grep -q '^\[TB\] PASS' sim/rules.txt || st=1
sim/rules/Vtb_mist_ep3_smp4 "+IMEM=programs/build/fault.hex" +FAULTS | grep '^\[FAULT\]' | sort -s -k3,3 > sim/fault.txt
if diff programs/mist_ep3_fault.expected sim/fault.txt; then echo "FAULTS: PASS"; else echo "FAULTS: FAIL"; st=1; fi
exit $st
