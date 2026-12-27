# Verification and test report: MIST-EP3

MIST-EP3 is a cluster of 2 to 4 RV32IMAC harts on one shared data memory. The harts have no CSRs and no
trap handler. All results below belong to RTL commit `3015ef9`. Simulator: Verilator 5.036.

## 1. Summary

| Method | Result |
| :--- | :--- |
| Formal proof of atomicity, reservations and waiting time | proved for 2, 3 and 4 harts |
| Random multi-hart programs with a checker | 19,000,020 instructions, 0 errors |
| RISC-V architecture tests (`riscv-arch-test` `ff048d2`, Sail 0.17.1 reference), unprivileged, one hart | **89 / 89** |
| Upstream `riscv-tests` (`d11abcf`), one hart | 62 / 62 |
| Repository regression (`run_tests.sh`) | 6 / 6 scripts |

## 2. Repository regression

`run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with
`tests/expected.txt`. FAIL lines come from negative controls, which must fail.

| Script | What it checks | PASS lines | FAIL lines |
| :--- | :--- | :---: | :---: |
| `build.sh` | 2 harts: smoke program | 1 | 0 |
| `build_smp4.sh` | 4 harts: shared counter with `MLR` / `MSC` | 1 | 0 |
| `run_lrsc_std.sh` | 4 harts: shared counter with `LR.W` / `SC.W` | 1 | 0 |
| `run_rules.sh` | 4 harts: the rules in the table below, and the faults that each hart reports | 2 | 0 |
| `run_debug.sh` | Halt, resume, register access | 1 | 0 |
| `build_rvfi.sh` | Consistency of the retirement trace, with a negative control | 1 | 2 |

`programs/mist_ep3_rules.S`:

| Check | Rule |
| :---: | :--- |
| 0 | 4 harts add to two shared counters with `AMOADD`, `LR` / `SC` and `MADD`, back to back: no addition is lost |
| 1 | Byte stores of one hart survive atomics of the others on the same word |
| 2 | `FENCE` ignores its register fields; encodings that are not implemented have no effect |
| 3 | Misaligned atomics have no effect |
| 4 | Custom atomics outside the shared memory read zero |
| 5 | A byte store to the mailbox changes one byte |
| 6 | A write of another hart to the mailbox ends a reservation there |

## 3. Formal proof

`tests/formal/smp_atomic.sh` proves with k-induction, in two parts:

- **Hart:** every hart keeps the rules of the bus (`bus_rules.svh`), and `SC` writes only while its reservation holds, which
  any write of another hart to the word ends. The register file, the multiplier and the program are arbitrary.
- **SoC with 2, 3 and 4 harts** that do anything within these rules: at most one hart is served in a cycle; the write of an
  atomic follows its read directly, so no other hart can write in between; every write to the shared memory or the mailbox is
  announced to all other harts; `MSC` writes only while its reservation holds; a request waits at most 2 (N − 1) cycles.

The waiting time is exact: the proof tool also shows a case that reaches it.

## 4. Random multi-hart programs

Every hart runs its own random program: standard and custom atomics, both kinds of reservation, also mixed,
byte, halfword and word accesses, misaligned accesses, multiplications, divisions and branches. All harts work on
1 to 4 shared words. The checker (`verif/smp/`) repeats every bus access, in the order of the grants, on one
golden memory and compares every instruction of every hart with a model. A run passes only if

- every aligned access takes effect at one moment, in program order (sequential consistency, which is stronger than RVWMO);
- every atomic reads and writes at one moment;
- no `SC` succeeds after another hart has written the word, and none fails without a reason;
- no request waits longer than 2 (N − 1) cycles for the bus; the longest waits seen were 2, 4 and 6 cycles.

| Harts | Instructions | AMOs | Custom atomics | `SC` succeeded / failed | `MSC` succeeded / failed | Reservations ended by other harts | Errors |
| :---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| 2 | 5,000,005 | 584,263 | 285,314 | 258,436 / 178,018 | 181,390 / 248,165 | 328,220 | 0 |
| 3 | 6,000,005 | 692,129 | 343,949 | 219,572 / 295,747 | 165,037 / 342,654 | 571,474 | 0 |
| 4 | 8,000,010 | 919,625 | 461,023 | 227,562 / 457,804 | 175,261 / 504,355 | 902,852 | 0 |

Seven bugs planted in copies of the RTL, among them a missing bus lock and missing announcements of writes, were all found.

## 5. RISC-V architecture tests

One hart, with a bus that is granted after a random number of cycles. Every test compares its results with values
computed by the Sail RISC-V model. The privileged tests need CSRs and traps, which the harts do not have.

| Group | Passed |
| :--- | :---: |
| I | 39 / 39 |
| M, Zmmul | 12 / 12 |
| Zaamo, Zalrsc | 11 / 11 |
| Zca | 26 / 26 |
| Zifencei | 1 / 1 |
| **Total** | **89 / 89** |

`rv32ui`, `rv32um`, `rv32ua` and `rv32uc` of the upstream `riscv-tests`: 62 of 62 pass. Their usual environment needs CSRs, so a
small one was used that starts the test directly and reports the result with a store.

In both suites the test bench lets stores change the instruction memory. The SoC in this repository does not.

## 6. Reproducing the results

```bash
./run_tests.sh                          # section 2, needs Verilator and a RISC-V GCC
tests/formal/smp_atomic.sh <work dir>   # section 3, needs yosys with slang and Boolector
```

Random programs and architecture tests: [verif/README.md](verif/README.md).
