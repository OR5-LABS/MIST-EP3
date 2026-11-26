<div align="center">

# MIST-EP3

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMA-green" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-SMP%20Atomics%20%2B%20LR%2FSC-purple" alt="Extensions"/>
  <img src="https://img.shields.io/badge/Architecture-Multi--Core%20SMP%20Cluster-blue" alt="Architecture"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A scalable, fully verified **RV32IMA** multi-core SMP (Symmetric Multi-Processing) processor node in synthesizable SystemVerilog. Built around a modular multi-cycle tiled hart microarchitecture, MIST-EP3 provides true hardware multi-threading across 2 to 4 harts, complete with a round-robin shared-bus arbiter, hardware read-modify-write atomics, an inter-hart reservation unit for `LR.W`/`SC.W` with store-invalidation bus snooping, and inter-core mailbox signaling.

<!-- Architectural diagram on hold per project roadmap -->

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMA` + Custom-0 SMP Sync Extensions |
| **Microarchitecture** | Multi-cycle FSM tile (`FETCH` → `EXEC` → `LOAD/STORE/AMO` → `WB`) |
| **Multi-Core Topology** | 2-Hart or 4-Hart symmetric tiled cluster with round-robin arbitration |
| **Atomics** | Standard RV32A (`LR.W`, `SC.W`, `AMO<OP>.W`) + Custom-0 (`MTAS`, `MSWAP`, `MADD`, `MLR`, `MSC`) |
| **Cache / Bus Coherence**| Bus-snooped reservation registers: cross-hart writes invalidate racing reservations |
| **Inter-Hart Mailbox** | 1-word hardware mailbox aperture with interrupt/pending flags |
| **Privilege Modes** | Machine (M) privilege mode |
| **Bus Interfaces** | Zero-latency tightly-coupled Harvard memories (64 KB IMEM, 64 KB DRAM, CLINT, tohost) |
| **Debug** | RISC-V External Debug via JTAG (debug spec 0.13.2, DTM + DM) |
| **Arch Compliance** | Official Berkeley `riscv-tests` suite (59/59 PASS, 1 skipped) |
| **Simulation Engine** | Cycle-accurate Verilator 5.x harness |
| **Target FPGA** | AMD Xilinx Artix-7 100T (Digilent Arty A7) |

---

## Features

- **Predictable, Contention-Minimized Multi-Cycle Tile:** Each hart requests the shared bus only during memory load, store, or atomic cycles. Internal computation overlaps freely without contention.
- **Hardware Indivisible Atomics:** Full standard RISC-V `A` extension atomics executed as an indivisible two-beat read-modify-write sequence via bus locking.
- **Genuine Reservation Snooping:** Real hardware reservation unit tracks per-hart `{valid, addr}`. Any store or atomic commit from another hart automatically clears matching reservations, guaranteeing forward progress in lock-free CAS and spinlock loops.
- **Custom-0 SMP Sync Primitives:** Direct hardware synchronization opcodes (`MTAS`, `MSWAP`, `MADD`, `MLR`, `MSC`) and direct hart identification (`MHART`).
- **Hardware Misaligned Data Handling:** Memory requests spanning word boundaries are sequenced automatically into two consecutive bus beats without faulting.
- **Verilator-First Simulation:** Modernized build infrastructure using high-performance cycle-accurate Verilator harnesses for smoke testing, concurrency stress, ISA compliance, and standard benchmarks.
- **Clean Synthesizable RTL:** Pure SystemVerilog design with no proprietary IP cores or vendor-locked primitives.

---

## Resource Utilization

Synthesized and implemented with **AMD Vivado** targeting the **Digilent Arty A7-100T** FPGA (`xc7a100tcsg324-1`).

| Component / Target | Slice LUTs | Logic LUTs | Memory LUTs | Registers (FF) | DSP48E1 | Block RAM | LUT Utilization |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **MIST-EP3 Core (OOC)** | **2,372** | 2,324 | 48 | **1,008** | **12** | **0** | **3.7%** |

## Benchmark Metrics

Measured in cycle-accurate Verilator simulation and bare-metal execution on physical FPGA silicon targeting the **Digilent Arty A7-100T** (`xc7a100tcsg324-1`).

| Benchmark | Simulation (Verilator) | FPGA (Arty A7-100T @ 50 MHz) |
| :--- | :--- | :--- |
| **CoreMark 1.0** (10 iterations) | **0.7405 CoreMark/MHz** (~0.74) (1,350,350.7 cycles/iter, CRC Validated) | **0.7405 CoreMark/MHz** (37.03 CoreMark, 1,350,350.7 cycles/iter, CRC Validated) |
| **Dhrystone 2.1** (1,000 runs) | **0.259 DMIPS/MHz** (CPI = 4.449, 456 Dhrystones/sec/MHz) | **0.259 DMIPS/MHz** (12.95 DMIPS, 456 Dhrystones/sec/MHz) |

```bash
# Run CoreMark simulation
cd coremark && ./run_coremark_10.sh

# Run Dhrystone simulation
cd dhrystone && ./run_dhrystone.sh

# Build & run benchmarks on physical Arty A7-100T FPGA
cd coremark && ./run_coremark_arty.sh
cd dhrystone && ./run_dhrystone_arty.sh
```

Detailed results, compiler flags, and methodology: **[benchmark.md](benchmark.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation for benchmarks & verification |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders, co-simulation, report generation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware, test suites, and benchmarks |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Arty A7 |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A top-level **Makefile** covers standard workflows. For fine-grained simulation control, every action is also accessible via `build.sh`.

### Makefile targets

```bash
make              # compile RTL + run SMP dual-hart smoke via Verilator
make sim          # run 2-hart SMP smoke test
make coremark     # run CoreMark 1.0 benchmark (10 iterations via Verilator)
make dhrystone    # run Dhrystone 2.1 benchmark (1,000 runs via Verilator)
make bench        # run complete benchmark suite (CoreMark + Dhrystone)
make isa          # run official Berkeley riscv-tests ISA suites (RV32IMA)
make test         # full regression check against tests/expected.txt
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### All `build.sh` actions

```bash
./build.sh                # run 2-hart SMP smoke test in Verilator
./build_smp4.sh           # run 4-hart custom MLR/MSC stress runner
./run_lrsc_std.sh         # run 4-hart standard lr.w/sc.w stress runner
./run_isa.sh              # run official Berkeley riscv-tests ISA suite
./run_debug.sh            # RISC-V Debug Module test runner
./build_rvfi.sh           # RVFI formal retirement test runner
./run_tests.sh            # automated test battery gate against tests/expected.txt
```

### What each test covers

| Test | Target | What it covers |
| :--- | :--- | :--- |
| `2-Hart SMP Smoke` | `make sim` (`./build.sh`) | Dual-hart execution, mailbox, custom atomics, LR/SC |
| `4-Hart Custom Atomics` | `./build_smp4.sh` | 4 harts concurrent increment with MLR/MSC |
| `4-Hart Standard Atomics`| `./run_lrsc_std.sh` | 4 harts concurrent increment with standard `lr.w`/`sc.w` |
| `Debug Module` | `./run_debug.sh` | RISC-V Debug Module abstract commands & registers |
| `RVFI Formal Checker` | `./build_rvfi.sh` | Formal retirement verification interface |
| `ISA Compliance` | `make isa` | Berkeley `riscv-tests` (`ui`, `um`, `ua`) across 59 test suites |
| `Regression Gate` | `make test` | Automated regression battery checked against `tests/expected.txt` |

Full pass/fail results, logs, and per-test details: **[tests_report.md](tests_report.md)**.

---

## RISC-V Architectural Compliance

MIST-EP3 is verified against the official **Berkeley ISA compliance suite** (`riscv-tests`), running through high-performance Verilator simulation.

### Official Berkeley ISA Tests (`riscv-tests`)

```bash
./run_isa.sh                        # run all 59 compliance tests via Verilator
```

| Suite | Scope / Instructions | Tests Passing / Total |
| :--- | :--- | :---: |
| `rv32ui` | Base Integer (ADDI, LUI, branches, loads, stores, shifts) | 39 / 39 *(1 skipped: `fence_i`)* |
| `rv32um` | Multiply & Divide (MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU) | 8 / 8 |
| `rv32ua` | Atomics (`amoadd`, `amoand`, `amomax`, `amomin`, `amoor`, `amoswap`, `lrsc`) | 12 / 12 |
| **Total** | | **59 / 59 (100% Passing)** |

---

## SMP & Custom-0 Atomics Instruction Reference

All custom SMP instructions use the RISC-V custom-0 major opcode (`0x0B`).

| funct3 | Mnemonic | Operation | Description |
| :---: | :--- | :--- | :--- |
| `0x0` | `MTAS rd, (rs1)` | `rd = mem[rs1]; mem[rs1] = 1` | Atomic Test-and-Set: single-cycle RMW |
| `0x1` | `MSWAP rd, rs2, (rs1)` | `rd = mem[rs1]; mem[rs1] = rs2` | Atomic Swap: indivisible register-memory exchange |
| `0x2` | `MADD rd, rs2, (rs1)` | `rd = mem[rs1]; mem[rs1] += rs2` | Atomic Fetch-and-Add: single-cycle RMW arithmetic |
| `0x3` | `MLR rd, (rs1)` | `rd = mem[rs1]; arm_resv(rs1)` | Custom Load-Reserved on shared memory aperture |
| `0x4` | `MHART rd` | `rd = HART_ID` | Read hart identity straight into GPR (no CSR needed) |
| `0x5` | `MSC rd, rs2, (rs1)` | `if valid: mem[rs1]=rs2, rd=0; else rd=1`| Custom Store-Conditional with cross-hart invalidation |

### Memory Map

| Address Range | Size | Access | Description |
| :--- | :---: | :---: | :--- |
| `0x0000_0000 - 0x0000_FFFF` | 64 KB | R/W | Instruction Memory (IMEM) |
| `0x1000_0008` | 4 B | R/W | Inter-Hart Mailbox Data Register (`mbox`) |
| `0x1000_000C` | 4 B | R | Inter-Hart Mailbox Status Register (`status`) |
| `0x0200_BFF0` | 4 B | R/W | CLINT `minstret` / instruction counter |
| `0x0200_BFF8` | 8 B | R/W | CLINT `mtime` timer register |
| `0x2000_0000` | 4 B | W | Mailbox `tohost` simulation control |
| `0x5C00_0000` | 4 B | W | Simulation UART (character console out) |
| `0x8000_0000 - 0x8000_FFFF` | 64 KB | R/W | Coherent Shared Data Memory (DRAM) |

---

## Repository Layout

```
MIST-EP3/
├── Makefile                    top-level build & test automation entry point
├── README.md                   core overview, specifications, and documentation
├── benchmark.md                detailed performance benchmarks (CoreMark, Dhrystone)
├── tests_report.md             complete verification & compliance test report
├── build.sh                    core simulation runner (Verilator-based 2-hart SMP smoke)
├── build_smp4.sh               Verilator-based 4-hart custom MLR/MSC stress runner
├── run_lrsc_std.sh             Verilator-based 4-hart standard lr.w/sc.w stress runner
├── run_isa.sh                  official Berkeley riscv-tests runner (Verilator)
├── run_debug.sh                RISC-V 0.13.2 Debug Module test runner
├── build_rvfi.sh               RVFI formal retirement test runner
├── run_tests.sh                automated test battery gate against expected.txt
├── rtl/                        core synthesizable SystemVerilog RTL
│   ├── mist_ep3_core.sv        top-level RV32IMA multi-cycle tiled hart
│   └── mist_ep3_soc.sv         SMP SoC with multi-hart arbiter & atomics
├── shared/                     vendored leaf cells
│   └── three_sipp_esr/rtl/     ALU, MULDIV, Register File, ImmGen, RVC
├── bench/                      cycle-accurate Verilator benchmark suite & reporting
│   ├── Makefile                benchmark compilation & execution harness
│   ├── common/                 bare-metal runtime (crt0.S, printf.c, bench.ld)
│   ├── coremark/               CoreMark 1.0 bare-metal port
│   ├── dhrystone/              Dhrystone 2.1 bare-metal port
│   ├── results/                execution logs and performance reports
│   └── verilator/              cycle-accurate bench_top wrapper & C++ harness
├── programs/                   directed scalar & multi-hart test generators
├── tb/                         SystemVerilog simulation testbenches
├── tests/                      regression baselines (expected.txt)
└── third_party/compliance/     official Berkeley riscv-tests source tree
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
