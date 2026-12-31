# Test report: MIST-EP3

MIST-EP3 has 2 to 4 multi-cycle RV32IMAC harts on one shared data memory.

| | |
| :--- | :--- |
| Tested RTL | commit `75c017f` |
| Simulator | Verilator 5.036 |
| Compiler | xPack GCC 14.2.0; GCC 15 for the architecture tests |
| Reference models | Spike `7d673bd`, Sail RISC-V model 0.17.1 |
| FPGA tool and board | AMD Vivado 2023.2, Digilent Arty A7-100T |
| Formal tools | yosys with slang, yosys-smtbmc, Boolector |

## 1. Summary

| Test | What it checks | Amount | Result | Section |
| :--- | :--- | :--- | :--- | :---: |
| Repository regression | All test scripts of the repository | 4 scripts | 4 / 4 | 2 |
| Directed tests | Locks, mailbox, shared counters, rules, debug port | 4 programs, 8 rules | pass | 3 |
| Architecture tests | Instructions, CSRs, traps, interrupts of one hart | 145 programs | 145 / 145 | 4 |
| Random programs against Spike | State of one hart after every instruction | 8,000,000 instructions | 0 differences | 5 |
| Upstream `riscv-tests` | RV32IMAC and machine mode, one hart | 78 programs | 76 / 78 | 6 |
| Formal proof | Atomics, bus order, fairness | one hart; bus with 2, 3 and 4 harts | proved | 7 |
| Random multi-hart programs | Memory order and atomics on 2, 3 and 4 harts | 180,000,104 instructions | 0 errors | 8 |
| All instruction codes | Decoder against the specification | 2^30 32-bit codes, every 16-bit code | 0 errors | 9 |
| Changed copies of the RTL | Quality of the test benches | 14 changes | 13 found, 1 without effect | 10 |
| CoreMark, Dhrystone on the board | Scores at 100 MHz, 4 harts and 1 hart | 30.7 s, 29.7 s, 4.1 s | validated | 11 |

## 2. Repository regression

`run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with
`tests/expected.txt`. FAIL lines come from negative controls, which must fail.

| Script | What it checks | PASS lines | FAIL lines | Result |
| :--- | :--- | :---: | :---: | :---: |
| `build.sh` | Directed programs on 2 and 4 harts | 4 | 0 | pass |
| `run_smp.sh` | 40 random programs for each of 2, 3 and 4 harts, 4,000 instructions for each hart | 3 | 0 | pass |
| `run_debug.sh` | Debug port, with a negative control | 2 | 0 | pass |
| `run_negative.sh` | Two bugs in the atomics and a missing debugger write are found | 0 | 6 | pass |

## 3. Directed tests

| Program or bench | Harts | What it covers |
| :--- | :---: | :--- |
| `programs/mist_ep3_smoke.S` | 2 | `MADD`, `MTAS`, `MSWAP`, `MLR`, `MSC`, `MHART`, mailbox, hand-over of data between two harts |
| `programs/mist_ep3_smp4.S` | 4 | Shared counter with `MLR` / `MSC` |
| `programs/mist_ep3_lrsc_std.S` | 4 | Shared counter with `LR.W` / `SC.W` and `AMOADD.W` |
| `programs/mist_ep3_rules.S` | 4 | The rules in the table below |
| `tb/tb_mist_ep3_debug.sv` | 2 | Hart 0: halt, read and write of registers and debug CSRs, resume, EBREAK into debug mode |

`programs/mist_ep3_rules.S`:

| Check | Rule |
| :---: | :--- |
| 0 | Four harts add to the same words with `AMOADD`, `LR`/`SC` and `MADD`, back to back: no addition is lost |
| 1 | Swaps and byte stores to the same word: no byte of another hart disappears |
| 2 | Undefined instructions trap, with the instruction in `mtval`; `FENCE` ignores its register fields |
| 3 | Misaligned atomics trap and change nothing |
| 4 | A custom atomic outside the memory reads 0 and changes no other word |
| 5 | A byte store to the mailbox changes one byte; the mailbox flag |
| 6 | A write of another hart to the mailbox ends a reservation there |
| 7 | Every hart has its own CSRs and traps; `mhartid` and `MHART` agree |

## 4. RISC-V architecture tests

Suite: `riscv-arch-test` `ff048d2`. Every test compares its results with values computed by the Sail RISC-V model 0.17.1. Compiler: GCC 15.
Bench: the core with a 16 MB RAM and test devices for the timer, software and external interrupts.
Hart 0 runs the tests; hart 1 uses the same memory without a pause.

| Group | Passed |
| :--- | :---: |
| I | 39 / 39 |
| M | 8 / 8 |
| Zmmul | 4 / 4 |
| Zaamo | 9 / 9 |
| Zalrsc | 2 / 2 |
| Zca | 26 / 26 |
| Zicsr | 6 / 6 |
| Zicntr | 2 / 2 |
| Zifencei | 1 / 1 |
| Exceptions | 7 / 7 |
| Interrupts | 12 / 12 |
| Machine-mode CSRs and trap return (Sm) | 29 / 29 |
| **Total** | **145 / 145** |

## 5. Random programs against Spike

Random programs run at the same time on hart 0 and on Spike. For the custom instructions Spike executes the standard ones that do the
same. After every instruction the bench compares the address, the register result, the memory writes and the trap state.

The generator writes straight code, branches, loops, calls, self-modified code, multiplications and divisions, compressed instructions,
aligned and misaligned loads and stores, atomics and `LR`/`SC` pairs, CSR accesses, undefined codes, traps and interrupts.
Timer, software and external interrupts arrive at random times; many of them directly after the CSR write or `MRET` that enables them.
The custom synchronisation instructions and undefined codes of their opcode are mixed in.

| Configuration | Seeds | Instructions | Differences |
| :--- | :---: | ---: | ---: |
| Hart 0 alone on the memory | 1000 – 1499, 8,000 instructions each | 4,000,000 | 0 |
| Hart 1 loads from the same memory all the time | 1000 – 1499, 8,000 instructions each | 4,000,000 | 0 |

| | |
| :--- | ---: |
| Instructions, half of them beside a hart that uses the memory all the time | 8,000,000 |
| Traps | 246,678 |
| Interrupts | 544,790 |
| Custom instructions | 199,967 |
| Illegal codes in the custom opcode | 24,684 |
| Clock cycles in which hart 0 waited for the other one | 364,522 |
| Differences | 0 |

Differences that the specification allows are accepted and counted by name: a failing `SC` after another store, atomic or trap of
the hart, the exception type of misaligned atomics, `mtvec` with direct mode, `marchid`, cycle counters, interrupt lines in `mip`.

## 6. Upstream riscv-tests

Hart 0 runs the tests; hart 1 uses the same memory without a pause. Commit `d11abcf`, physical memory, GCC 14.2.0.

| Group | Passed |
| :--- | :---: |
| rv32ui | 43 / 43 |
| rv32um | 8 / 8 |
| rv32ua | 10 / 10 |
| rv32uc | 1 / 1 |
| rv32mi | 14 / 16 |
| **Total** | **76 / 78** |

| Program | Reason |
| :--- | :--- |
| `rv32mi/breakpoint` | For cores with trigger registers |
| `rv32mi/pmpaddr` | For cores with physical memory protection |

## 7. Formal proof

`tests/formal/smp_atomic.sh`: yosys with slang, yosys-smtbmc, Boolector, k-induction with k = 2. The proof holds for any number of clock cycles.

| Part | Configuration | Result |
| :--- | :--- | :---: |
| Hart | `mist_es_core` with `SMP` = 1; register file, multiplier and program arbitrary | proved |
| Bus | 2 harts | proved |
| Bus | 3 harts | proved |
| Bus | 4 harts | proved |

Each part assumes the rules that the other one proves. The harts in the proof of the bus do anything within these rules.

| Part | Property |
| :--- | :--- |
| Hart | A request is presented only when the last one is done, and with a raised lock only when the hart owns the memory |
| Hart | An atomic owns the memory from its read to its write, `LR` until the reservation is set |
| Hart | `SC` writes only while its reservation holds; a write of another hart to the word ends it |
| Bus | One access at a time; every request is served once, with its own address, data and byte enables |
| Bus | While a hart owns the memory, no other hart gets it |
| Bus | A load goes on one cycle after its access, a store not before its access |
| Bus | No waiting hart is overtaken twice by the same other hart; a free bus serves a hart whenever one asks |

The proof tool also reaches these situations: ownership while others wait, all harts asking at once, and a hart that has been overtaken by every other
one. For three broken designs (ownership that ends early, `LR` without ownership, no announcement of writes) the proof fails, as it must.

## 8. Random multi-hart programs

Every hart runs its own random program: standard and custom atomics, also mixed, byte, halfword and word accesses, misaligned
accesses, multiplications, divisions and branches. All harts work on 1 to 4 shared words. The checker (`verif/smp/`) repeats every access, in the
order of the memory port, on one golden memory and compares every instruction of every hart with a model. A run passes only if

- the accesses of every hart arrive in program order, with the right address, data and byte enables (sequential consistency, which is
  stronger than RVWMO);
- no other hart has access between the read and the write of an atomic, or between the decision and the write of an `SC`;
- no `SC` succeeds after another hart has written the word, and none fails without a reason;
- no request waits longer than 8 (N − 1) cycles.

Seeds 5000 – 5999 for each number of harts, 20,000 instructions for each hart.

| Harts | Instructions | AMOs, standard / custom | `SC` succeeded / failed | `MSC` succeeded / failed | Reservations ended by other harts | Longest wait | Errors |
| :---: | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| 2 | 40,000,017 | 4,358,343 / 2,186,822 | 1,917,694 / 1,357,992 | 2,072,006 / 1,222,102 | 2,081,467 | 7 cycles | 0 |
| 3 | 60,000,035 | 6,543,733 / 3,287,254 | 2,043,364 / 2,876,857 | 2,224,806 / 2,711,376 | 5,069,431 | 14 cycles | 0 |
| 4 | 80,000,052 | 8,736,791 / 4,383,691 | 2,008,338 / 4,554,180 | 2,159,486 / 4,412,693 | 8,473,439 | 21 cycles | 0 |

## 9. Check of all instruction codes

Every 32-bit code (all 2^30 codes with the low bits 11) and every 16-bit code goes through the decode logic of the core. The illegal-instruction
signal is compared with the specification, taken from `riscv-opcodes`; for the standard scalar and
floating-point instructions this reference was itself compared with Spike, code by code.

| | |
| :--- | :--- |
| RTL | `dd7f7b1`, rtl identical to the tested commit |
| Declared instructions | RV32IMAC, Zicsr, Zifencei, synchronisation instructions |
| Configuration | One hart, machine mode |
| Undefined codes that run | 0 |
| Legal codes that trap | 0 |

## 10. Test bench quality

Fourteen changes were made, one at a time, in copies of the RTL:

| Change | Found by |
| :--- | :--- |
| No ownership for atomics | Random multi-hart programs |
| Ownership that others can break | Random multi-hart programs |
| Writes are not announced to the other harts | Random multi-hart programs |
| Wrong announcements of writes | Random multi-hart programs |
| `SC` ignores the address | Random multi-hart programs |
| `LR` without ownership | Random multi-hart programs |
| `MTAS` stores `rs2` | Random multi-hart programs |
| Loads do not wait | Random multi-hart programs |
| Stores do not wait | Random multi-hart programs |
| No round robin | Random multi-hart programs |
| Mixed byte enables | Random multi-hart programs |
| Equal hart numbers | Random multi-hart programs |
| Ownership ends one cycle early | Formal proof |
| A condition is left out when ownership is given | Without effect: the proof holds without the condition |

Negative controls in the regression: atomics without sole use of the memory, writes that are not announced, and a debugger write that is left out. All are
reported.

## 11. Benchmarks on the board

Method: Digilent Arty A7-100T, program and data in block RAM, xPack GCC 14.2.0, `-march=rv32im_zicsr`. CoreMark uses the unmodified EEMBC sources
(MD5 sums checked) with the performance seeds; Dhrystone is built without inlining. Each run is timed by the cycle counter of the SoC and by
the PC that receives the report.

| | CoreMark, 4 harts | CoreMark, 1 hart | Dhrystone 2.1, 1 hart |
| :--- | :---: | :---: | :---: |
| Score | **652.1 CoreMark**, 6.521 per MHz | 168.4 CoreMark, 1.684 per MHz | 68.7 DMIPS, 0.687 per MHz |
| Iterations | 4 × 5,000 | 5,000 | 500,000 |
| Cycles | 3,067,221,015 | 2,969,890,594 | 414,500,040 |
| Time from the cycle counter | 30.67 s | 29.70 s | 4.15 s |
| Time measured by the PC | 30.67 s | 29.71 s | 4.14 s |
| Result check | Checksums of all four copies correct | Checksums correct | Correct |

The scores are computed from the cycle counts and rounded.

In the first run every hart has its own copy of the benchmark; in the others three harts stand still.

Compiler options, CoreMark: `-O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting
-fno-if-conversion2`. Dhrystone: `-O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`.

## 12. FPGA implementation

AMD Vivado 2023.2, `xc7a100tcsg324-1` (slowest speed grade), benchmark design with block RAM, after place and route.

| | |
| :--- | :--- |
| Clock | 100 MHz, timing met |
| Setup slack | +0.072 ns |
| Hold slack | +0.092 ns |

| Part | LUTs | of these memory | Registers | DSP | RAMB36 / RAMB18 |
| :--- | ---: | ---: | ---: | :---: | :---: |
| Benchmark design | 8,647 | 176 | 3,676 | 16 | 56 / 0 |
| Four harts and the bus | 8,591 | 176 | 3,535 | 16 | 0 / 0 |
| Hart 0 | 2,048 | 44 | 813 | 4 | 0 / 0 |
| Hart 1 | 2,081 | 44 | 814 | 4 | 0 / 0 |
| Hart 2 | 2,105 | 44 | 814 | 4 | 0 / 0 |
| Hart 3 | 2,090 | 44 | 814 | 4 | 0 / 0 |
| Memory bus | 255 | 0 | 280 | 0 | 0 / 0 |

## 13. Tool versions

| Round | Verilator | RISC-V GCC | Commit | Regression |
| :--- | :--- | :--- | :---: | :---: |
| Main round | 5.036 | 14.2.0 | `75c017f` | 4 / 4 |
| Versions of the GitHub workflow (Ubuntu 24.04) | 5.020 | 13.2 | `ec70859` | 4 / 4 |

## 14. Errors found and fixed

| Error | Found by | Fixed in |
| :--- | :--- | :---: |
| `LR.W` reservations survived writes of other harts, so updates were lost | Shared counter on 4 harts | `d97b357` |
| Another hart could write between the read and the write of an `AMO` | Shared counter on 4 harts | `d97b357` |
| With 3 or 4 harts the bus lock was lost when atomics followed each other | Random multi-hart programs, formal proof | `3015ef9` |
| `FENCE` and undefined codes wrote a register; misaligned atomics had an effect | Rule program, architecture tests | `3015ef9` |
| Byte stores to the mailbox changed all bytes; writes to the mailbox left reservations | Rule program | `3015ef9` |

## 15. Reproducing the results

```bash
./run_tests.sh                                                # regression
verif/act/run.sh <vtop> <elf dir> <results file>              # architecture tests
verif/spike/run.sh <spike> <spike build> <work dir> 1000 500 8000   # comparison with Spike
verif/smp/run.sh <work dir> 4 5000 1000 20000                 # random programs on 4 harts
tests/formal/smp_atomic.sh <work dir>                         # formal proof
```

Set-up of the reference models: [verif/README.md](verif/README.md). Board: [fpga/arty_bench/README.md](fpga/arty_bench/README.md).
