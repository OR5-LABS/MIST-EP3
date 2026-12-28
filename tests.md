# Verification and test report: MIST-EP3

MIST-EP3 has 2 to 4 multi-cycle RV32IMAC harts with Zicsr, Zifencei and Zicntr, machine mode only, on one shared data memory. All
results below belong to RTL commit `75c017f`. Simulator: Verilator 5.036.

## 1. Summary

| Method | Result |
| :--- | :--- |
| Formal proof for 2, 3 and 4 harts | proved |
| Random programs on 2, 3 and 4 harts, checked against one golden memory | 180,000,104 instructions, 0 errors |
| Random programs compared with Spike, one hart beside a second one, interrupts included | 8,000,000 instructions, 0 differences |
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
| `run_debug.sh` | Halt, resume, register and CSR access, with a negative control | 2 | 0 |
| `run_negative.sh` | Two bugs in the atomics and a missing debugger write are found | 0 | 6 |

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

| Harts | Instructions | AMOs, standard / custom | `SC` succeeded / failed | `MSC` succeeded / failed | Reservations ended by other harts | Longest wait | Errors |
| :---: | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| 2 | 40,000,017 | 4,358,343 / 2,186,822 | 1,917,694 / 1,357,992 | 2,072,006 / 1,222,102 | 2,081,467 | 7 cycles | 0 |
| 3 | 60,000,035 | 6,543,733 / 3,287,254 | 2,043,364 / 2,876,857 | 2,224,806 / 2,711,376 | 5,069,431 | 14 cycles | 0 |
| 4 | 80,000,052 | 8,736,791 / 4,383,691 | 2,008,338 / 4,554,180 | 2,159,486 / 4,412,693 | 8,473,439 | 21 cycles | 0 |

Fourteen changes were made, one at a time, in copies of the RTL. Twelve were found by these random programs: no ownership for atomics,
ownership that others can break, missing or wrong announcements of writes, `SC` that ignores the address, `LR` without
ownership, `MTAS` that stores `rs2`, loads or stores that do not wait, no round robin, mixed byte enables and equal hart numbers. Ownership
that ends one cycle early is found by the proof only. The last one, a condition left out when ownership is given, has no effect: the proof
holds without it.

## 5. Comparison with Spike

Random programs run at the same time on hart 0 and on Spike, the RISC-V reference simulator. For the custom instructions Spike
executes the standard ones that do the same. After every instruction the bench compares the address, the register result, the memory
writes and the trap state. In half of the runs hart 1 loads from the same memory all the time.

| | |
| :--- | ---: |
| Instructions, half of them beside a hart that uses the memory all the time | 8,000,000 |
| Traps | 246,678 |
| Interrupts | 544,790 |
| Custom instructions | 199,967 |
| Illegal codes in the custom opcode | 24,684 |
| Clock cycles in which hart 0 waited for the other one | 364,522 |
| Differences | 0 |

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

Digilent Arty A7-100T with 4 harts, 100 MHz, code and data in block RAM. Each run is timed by the cycle counter of the SoC and by the
PC that receives the report. In the first run every hart has its own copy of the benchmark; in the others three harts stand still.

| | CoreMark, 4 harts | CoreMark, 1 hart | Dhrystone 2.1, 1 hart |
| :--- | :---: | :---: | :---: |
| Score | **652.1 CoreMark**, 6.520 per MHz | 168.4 CoreMark, 1.683 per MHz | 68.6 DMIPS, 0.686 per MHz |
| Iterations | 4 × 5,000 | 5,000 | 500,000 |
| Cycles | 3,067,221,015 | 2,969,890,594 | 414,500,040 |
| Time from the cycle counter | 30.67 s | 29.70 s | 4.15 s |
| Time measured by the PC | 30.67 s | 29.71 s | 4.14 s |
| Result check | Checksums of all four copies correct | Checksums correct | Correct |

AMD Vivado 2023.2, benchmark SoC after place and route: setup slack +0.072 ns, hold slack +0.092 ns. The four harts and the bus use
8,591 LUTs (176 of them as memory), 3,535 registers and 16 DSP blocks. Logs and reports: [fpga/arty_bench/results/](fpga/arty_bench/results/).

## 8. Reproducing the results

`./run_tests.sh` runs section 2; it needs Verilator, Python and a RISC-V GCC. `tests/formal/smp_atomic.sh <work dir>` runs section 3;
it needs yosys with slang and Boolector. The other sections: [verif/README.md](verif/README.md), [fpga/arty_bench/](fpga/arty_bench/).
