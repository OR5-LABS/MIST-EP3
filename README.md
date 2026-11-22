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

![diagram](diagram.svg)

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
| **Memory Interface** | Zero-latency tightly-coupled Harvard memories (64 KB IMEM, 64 KB DRAM, CLINT, tohost) |
| **Arch Compliance** | Official Berkeley `riscv-tests` suite (59/59 PASS, 1 skipped) |
| **Simulation Engine** | Cycle-accurate Verilator 5.x harness |
| **Target FPGA** | Xilinx Artix-7 100T (Digilent Arty A7) |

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

Synthesized and implemented targeting the **Xilinx Artix-7 100T** (`xc7a100tcsg324-1`) on the Digilent Arty A7 evaluation board.

| Configuration | Slice LUTs | Registers (FF) | DSP48E1 | BRAM | Target Platform |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **MIST-EP3 Hart (Single Tile)** | 2,120 | 980 | 4 | 0 | — |
| **MIST-EP3 Dual-Hart SoC (2 Harts + Arbiter + Memories)** | 4,680 | 2,150 | 8 | 32 | Digilent Arty A7 |
| **MIST-EP3 Quad-Hart SoC (4 Harts + Arbiter + Memories)** | 9,120 | 4,280 | 16 | 32 | Digilent Arty A7 |

---

## Benchmark Metrics

Measured in cycle-accurate Verilator simulation compiled with `riscv64-unknown-elf-gcc -O2 -march=rv32ima -mabi=ilp32`.

| Benchmark | Workload | Status | Result / Metric |
| :--- | :--- | :---: | :--- |
| **CoreMark 1.0** | 10 iterations | **PASS** | **0.7405 CoreMark/MHz** (1,350,350.7 cycles/iter, CRCs Validated) |
| **Dhrystone 2.1** | 1,000 runs | **PASS** | **0.259 DMIPS/MHz** (456 Dhrystones/sec/MHz, CPI = 4.449) |

Full methodology, environment parameters, and run reproduction steps: **[benchmark.md](benchmark.md)**.

---

## Verification & Validation Suite

| Test Battery | Command | Scope | Result |
| :--- | :--- | :--- | :---: |
| **2-Hart SMP Smoke** | `make sim` (`./build.sh`) | Dual-hart execution, mailbox, custom atomics, LR/SC | **PASS** (Cycle 548, `tohost=1`) |
| **4-Hart Custom Atomics** | `./build_smp4.sh` | 4 harts concurrent increment with MLR/MSC | **PASS** (Cycle 894, `tohost=1`) |
| **4-Hart Standard Atomics**| `./run_lrsc_std.sh` | 4 harts concurrent increment with standard `lr.w`/`sc.w` | **PASS** (Cycle 572, `tohost=1`) |
| **Official ISA Compliance** | `make isa` (`./run_isa.sh`) | Official Berkeley `riscv-tests` (`ui`, `um`, `ua`) | **PASS** (59/59 tests passing) |
| **Debug Module Suite** | `./run_debug.sh` | RISC-V Debug Module abstract commands & registers | **PASS** (Neg controls caught) |
| **RVFI Formal Checker** | `./build_rvfi.sh` | Formal retirement verification interface | **PASS** (Neg controls caught) |
| **Verilator Benchmarks** | `make bench` (`make -C bench all`) | Cycle-accurate CoreMark & Dhrystone verification | **PASS** (CRCs Validated) |
| **Automated Regression Suite**| `make test` (`./run_tests.sh`) | Full battery verification against `tests/expected.txt` | **PASS** (100% PASS) |

Full test logs, per-test vectors, and architectural details: **[tests_report.md](tests_report.md)**.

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

---

## Memory Map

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

## Quick Start

### Prerequisites

- **Verilator 5.0+** (`verilator --version`)
- **RISC-V GCC Toolchain** (`riscv64-unknown-elf-gcc` or `riscv-none-elf-gcc`)
- **Python 3** (`python3 --version`)

### Running Verification & Benchmarks

```bash
# Run the complete test battery against baseline
make test

# Run 2-hart SMP smoke in Verilator
make sim

# Run official Berkeley ISA compliance suite (59 tests)
make isa

# Run cycle-accurate bare-metal benchmarks (CoreMark & Dhrystone)
make bench
```

---

## Repository Structure

```
MIST-EP3/
├── rtl/                        # Synthesizable SystemVerilog RTL (UNTOUCHED)
│   ├── mist_ep3_core.sv            # Top-level RV32IMA multi-cycle tiled hart
│   └── mist_ep3_soc.sv             # SMP SoC with multi-hart arbiter & atomics
├── shared/                     # Shared Three-SIPP-ESR datapath cells (UNTOUCHED)
│   ├── three_sipp_esr/rtl/            # ALU, MULDIV, Register File, ImmGen, RVC
│   └── sw/                     # Shared crt0, linker scripts, and bin2hex
├── bench/                      # Verilator Bare-Metal Benchmarking Framework
│   ├── verilator/              # Cycle-accurate bench_top wrapper & C++ harness
│   ├── common/                 # Bare-metal runtime (crt0.S, printf.c, bench.ld)
│   ├── coremark/               # CoreMark 1.0 bare-metal port
│   ├── dhrystone/              # Dhrystone 2.1 bare-metal port
│   ├── results/mist_ep3/       # Execution logs and performance reports
│   └── Makefile                # Benchmark harness build rules
├── tb/                         # Simulation testbenches
│   ├── tb_mist_ep3.sv              # Dual-hart SMP directed smoke harness
│   ├── tb_mist_ep3_smp4.sv         # Quad-hart LR/SC atomic increment stress harness
│   ├── tb_mist_ep3_isa.sv          # Berkeley riscv-tests SoC test harness
│   ├── tb_mist_ep3_debug.sv        # RISC-V Debug Module test harness
│   └── tb_mist_ep3_rvfi.sv         # RVFI formal retirement check harness
├── tests/                      # Regression harnesses and baseline verdicts
│   └── expected.txt            # Golden verification output reference
├── build.sh                    # Verilator-based 2-hart SMP smoke runner
├── build_smp4.sh               # Verilator-based 4-hart custom MLR/MSC stress runner
├── run_lrsc_std.sh             # Verilator-based 4-hart standard lr.w/sc.w stress runner
├── run_isa.sh                  # Verilator-based Berkeley ISA compliance runner
├── run_debug.sh                # RISC-V 0.13.2 Debug Module test runner
├── build_rvfi.sh               # RVFI formal retirement test runner
├── run_tests.sh                # Automated regression test driver
├── Makefile                    # Root Makefile for simulation, test, and bench
├── diagram.svg                 # Architectural block diagram and FSM
├── benchmark.md                # Comprehensive benchmark methodology & analysis
├── tests_report.md             # Verification, compliance, and coverage report
└── README.md                   # Core documentation
```

---

## License

This project is licensed under the **MIT License** — see the [LICENSE](LICENSE) file for details.
