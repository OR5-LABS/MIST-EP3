# MIST-EP3 Verification & Test Report

Comprehensive report of directed SMP smoke tests, 4-hart concurrency stress batteries, official Berkeley `riscv-tests` architectural compliance, Debug Module verification, and RVFI formal retirement interface checks on the **MIST-EP3** (RV32IMA Multi-Core SMP Cluster) processor core and SoC.

---

## 1. Test Summary Matrix

| Test Category | Command | Target / Suite | Verdict | Passing / Total |
| :--- | :--- | :--- | :---: | :---: |
| **2-Hart SMP Smoke** | `make sim` (`./build.sh`) | Dual-hart execution, custom atomics, mailbox, LR/SC | **PASS** | 1/1 |
| **4-Hart Custom Atomics** | `./build_smp4.sh` | 4 harts concurrent increment with MLR/MSC | **PASS** | 1/1 |
| **4-Hart Standard Atomics**| `./run_lrsc_std.sh` | 4 harts concurrent increment with standard `lr.w`/`sc.w` | **PASS** | 1/1 |
| **Debug Module** | `./run_debug.sh` | RISC-V Debug Module abstract commands & registers | **PASS** | 1/1 (neg caught) |
| **RVFI Formal Checker** | `./build_rvfi.sh` | Formal retirement verification interface | **PASS** | 1/1 (neg caught) |
| **ISA Compliance** | `make isa` (`./run_isa.sh`) | Berkeley `riscv-tests` (`ui`, `um`, `ua`) | **PASS** | 59/59 (1 skipped) |
| **Verilator Benchmarks** | `make bench` (`make -C bench all`) | Cycle-accurate CoreMark 1.0 & Dhrystone 2.1 | **PASS** | 2/2 (CRCs Valid) |
| **Full Regression** | `make test` (`./run_tests.sh`) | Full battery verification against `tests/expected.txt` | **PASS** | 6/6 suites |

---

## 2. Berkeley ISA Compliance Breakdown (59/59 PASS, 1 Skipped)

- **`rv32ui` (Base Integer):** 41/41 passing (1 skipped: `fence_i` due to read-only IMEM fetch port).
- **`rv32um` (Multiply / Divide):** 8/8 passing.
- **`rv32ua` (Standard Atomics):** 10/10 passing (`amoadd_w`, `amoand_w`, `amomax_w`, `amomaxu_w`, `amomin_w`, `amominu_w`, `amoor_w`, `amoswap_w`, `amoxor_w`, `lrsc`).

*Note on Unrun Suites:*
- `rv32mi`: MIST-EP3 decodes SYSTEM opcodes as NOPs (machine CSRs and traps omitted).
- `rv32si`: MIST-EP3 implements Machine mode only (no S-mode or virtual memory).
- `rv32uf`, `rv32ud`: MIST-EP3 contains integer ALUs and iterative hardware multipliers/dividers.

All tests execute via cycle-accurate Verilator simulation.
