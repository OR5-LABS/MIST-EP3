# Verification and test report: MIST-EP3

MIST-EP3 has 2 to 4 multi-cycle RV32IMAC harts with Zicsr, Zifencei and Zicntr, machine mode only, on one shared data memory. All
results below belong to RTL commit `@@RTL@@`. Simulator: Verilator 5.036.

## 1. Summary

| Method | Result |
| :--- | :--- |
| Formal proof for 2, 3 and 4 harts | proved |
| Random programs on 2, 3 and 4 harts, checked against one golden memory | @@SMP@@ instructions, 0 errors |
| Random programs compared with Spike, one hart beside a second one, interrupts included | @@SPIKE@@ instructions, 0 differences |
| RISC-V architecture tests (`riscv-arch-test` `ff048d2`, Sail 0.17.1 reference), one hart beside a second one | **145 / 145** |
| Upstream `riscv-tests` (`d11abcf`), the same | 76 / 78 |
| Repository regression (`run_tests.sh`) | 4 / 4 scripts |

## 2. Repository regression

`run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with
`tests/expected.txt`. FAIL lines come from negative controls, which must fail.

| Script | What it checks | PASS lines | FAIL lines |
| :--- | :--- | :---: | :---: |
| `build.sh` | Directed programs: 2 harts with locks and mailbox, a shared counter on 4 harts with `MLR`/`MSC` and with `LR`/`SC`, and the rules below | 4 | 0 |
| `run_smp.sh` | 40 random programs for each number of harts, see section 4 | 3 | 0 |
| `run_debug.sh` | Halt, resume, register and CSR access, with a negative control | 1 | 0 |
| `run_negative.sh` | Two bugs in the atomics and a missing debugger write are found | 0 | @@NEG@@ |

`programs/mist_ep3_rules.S`, on 4 harts:

| Check | Rule |
| :---: | :--- |
| 0 | Four harts add to the same words with `AMOADD`, `LR`/`SC` and `MADD`, back to back: no addition is lost |
| 1 | Swaps and byte stores to the same word: no byte of another hart disappears |
| 2 | Instructions that do not exist trap, with the instruction in `mtval`; `FENCE` ignores its register fields |
| 3 | Misaligned atomics trap and change nothing |
| 4 | A custom atomic outside the memory reads 0 and changes no other word |
| 5 | A byte store to the mailbox changes one byte; the mailbox flag |
| 6 | A write of another hart to the mailbox ends a reservation there |
| 7 | Every hart has its own CSRs and traps; `mhartid` and `MHART` agree |

## 3. Formal proof

`tests/formal/smp_atomic.sh` proves with k-induction, in two parts:

- **Hart:** it presents a request only when its last one is done; an atomic owns the memory from its read to its write, `LR` until
  the reservation is set; `SC` writes only while its reservation holds, which any write of another hart to the word ends. The
  register file, the multiplier and the program are arbitrary.
- **Bus with 2, 3 and 4 harts** that do anything within these rules: one access at a time; every request is served once, with its own
  address, data and byte enables; while a hart owns the memory, no other hart gets it; a load goes on one cycle after its access, a
  store not before its access; no hart is overtaken twice by the same other hart.

The proof tool also shows that these situations occur: ownership while others wait, all harts asking at once, and a hart that has been
overtaken by every other one. Three broken designs (ownership that ends early, `LR` without ownership, no announcement of writes)
are not proved.

## 4. Random multi-hart programs

Every hart runs its own random program: standard and custom atomics, also mixed, byte, halfword and word accesses, misaligned
accesses, multiplications, divisions and branches. All harts work on 1 to 4 shared words. The checker (`verif/smp/`) repeats every
access, in the order of the memory port, on one golden memory and compares every instruction of every hart with a model. A run
passes only if

- the accesses of every hart arrive in program order, with the right address, data and byte enables (sequential consistency, which is
  stronger than RVWMO);
- no other hart has access between the read and the write of an atomic, or between the decision and the write of an `SC`;
- no `SC` succeeds after another hart has written the word, and none fails without a reason;
- no request waits longer than 8 (N − 1) cycles.

@@SMPTAB@@

@@PLANT@@

## 5. Comparison with Spike

Random programs run at the same time on hart 0 and on Spike, the RISC-V reference simulator. For the custom instructions Spike
executes the standard ones that do the same. After every instruction the bench compares the address, the register result, the memory
writes and the trap state. In half of the runs hart 1 loads from the same memory all the time.

@@SPTAB@@

## 6. RISC-V architecture tests

Every test compares its results with values computed by the Sail RISC-V model.

| Group | Passed |
| :--- | :---: |
| I | 39 / 39 |
| M, Zmmul | 12 / 12 |
| Zaamo, Zalrsc | 11 / 11 |
| Zca | 26 / 26 |
| Zicsr, Zicntr, Zifencei | 9 / 9 |
| Exceptions | 7 / 7 |
| Interrupts | 12 / 12 |
| Machine-mode CSRs and trap return (Sm) | 29 / 29 |
| **Total** | **145 / 145** |

`rv32ui`, `rv32um`, `rv32ua`, `rv32uc` and `rv32mi` of the upstream `riscv-tests`: 76 / 78 pass. `rv32mi/breakpoint` tests trigger
registers and `rv32mi/pmpaddr` physical memory protection, which this core does not have.

## 7. Benchmarks and FPGA implementation

@@BENCH@@

## 8. Reproducing the results

`./run_tests.sh` runs section 2; it needs Verilator, Python and a RISC-V GCC. `tests/formal/smp_atomic.sh <work dir>` runs section 3;
it needs yosys with slang and Boolector. The other sections: [verif/README.md](verif/README.md), [fpga/arty_bench/](fpga/arty_bench/).
