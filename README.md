<div align="center">

# MIST-EP3

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-green" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-SMP%20Atomics%20%2B%20LR%2FSC-purple" alt="Extensions"/>
  <img src="https://img.shields.io/badge/Architecture-Multi--Core%20SMP%20Cluster-blue" alt="Architecture"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

An **RV32IMAC** multi-core SMP (Symmetric Multi-Processing) node with 2 to 4 harts.

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC` + Custom-0 SMP Sync Extensions |
| **Microarchitecture** | Multi-cycle FSM tile (`FETCH` → `EXEC` → `LOAD/STORE/AMO` → `WB`) |
| **Multi-Core Topology** | 2-hart or 4-hart symmetric tiled cluster with round-robin arbitration |
| **Atomics** | Standard RV32A (`LR.W`, `SC.W`, `AMO<OP>.W`) + Custom-0 (`MTAS`, `MSWAP`, `MADD`, `MLR`, `MSC`) |
| **Bus Coherence** | Bus-snooped reservation registers: cross-hart writes invalidate racing reservations |
| **Inter-Hart Mailbox** | 1-word hardware mailbox with interrupt/pending flags |
| **Privilege Modes** | Machine (M) |
| **Bus Interfaces** | Zero-latency tightly-coupled Harvard memories (64 KB IMEM, 64 KB DRAM, CLINT, tohost) |
| **Debug** | RISC-V External Debug via JTAG (debug spec 0.13.2, DTM + DM) |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Low bus contention:** a hart requests the shared bus only for loads, stores and atomics
- **Indivisible atomics:** a two-beat read-modify-write with the bus locked
- **Misaligned loads and stores** complete in hardware as two memory accesses, without a trap
- **Plain SystemVerilog** without proprietary IP

---

## Resource Utilization

Synthesized and implemented using **AMD Vivado** for the `xc7a100tcsg324-1`.

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **MIST-EP3 Core** (OOC) | 2,372 | 0 | 12 |

---

## Benchmark Metrics

Measured on FPGA **Arty A7-100T**.

| Benchmark | At 50 MHz |
| :--- | :--- |
| **CoreMark 1.0** (10 iter) | **0.7405 CoreMark/MHz** |
| **Dhrystone 2.1** (1,000 runs) | **0.259 DMIPS/MHz** |

Detailed results: **[tests.md](tests.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders and co-simulation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware and test programs |
| **Vivado** | 2023.2 *(optional)* | FPGA builds |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

```bash
./build.sh            # 2-hart SMP smoke test
./build_smp4.sh       # 4-hart custom MLR/MSC stress test
./run_lrsc_std.sh     # 4-hart standard lr.w/sc.w stress test
./run_debug.sh        # RISC-V Debug Module test
./build_rvfi.sh       # RVFI formal retirement test
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

---

## SMP & Custom-0 Atomics Instruction Set

All custom SMP instructions use the RISC-V custom-0 major opcode (`0x0B`).

| funct3 | Mnemonic | Operation | Description |
| :---: | :--- | :--- | :--- |
| `0x0` | `MTAS rd, (rs1)` | `rd = mem[rs1]; mem[rs1] = 1` | Atomic Test-and-Set: single-cycle RMW |
| `0x1` | `MSWAP rd, rs2, (rs1)` | `rd = mem[rs1]; mem[rs1] = rs2` | Atomic Swap: indivisible register-memory exchange |
| `0x2` | `MADD rd, rs2, (rs1)` | `rd = mem[rs1]; mem[rs1] += rs2` | Atomic Fetch-and-Add: single-cycle RMW arithmetic |
| `0x3` | `MLR rd, (rs1)` | `rd = mem[rs1]; arm_resv(rs1)` | Custom Load-Reserved on shared memory aperture |
| `0x4` | `MHART rd` | `rd = HART_ID` | Read hart identity straight into GPR (no CSR needed) |
| `0x5` | `MSC rd, rs2, (rs1)` | `if valid: mem[rs1]=rs2, rd=0; else rd=1` | Custom Store-Conditional with cross-hart invalidation |

### Memory Map

| Address Range | Size | Access | Description |
| :--- | :---: | :---: | :--- |
| `0x0000_0000 – 0x0000_FFFF` | 64 KB | R/W | Instruction Memory (IMEM) |
| `0x1000_0008` | 4 B | R/W | Inter-Hart Mailbox Data Register (`mbox`) |
| `0x1000_000C` | 4 B | R | Inter-Hart Mailbox Status Register (`status`) |
| `0x0200_BFF0` | 4 B | R/W | CLINT `minstret` / instruction counter |
| `0x0200_BFF8` | 8 B | R/W | CLINT `mtime` timer register |
| `0x2000_0000` | 4 B | W | `tohost` simulation control mailbox |
| `0x5C00_0000` | 4 B | W | Simulation UART (character console out) |
| `0x8000_0000 – 0x8000_FFFF` | 64 KB | R/W | Coherent Shared Data Memory (DRAM) |

---

## Repository Layout

```
MIST-EP3/
├── rtl/
│   ├── mist_ep3_core.sv        RV32IMAC multi-cycle tiled hart
│   └── mist_ep3_soc.sv         SMP SoC with multi-hart arbiter & atomics
├── shared/                     shared leaf cells (ALU, MulDiv, RegFile, ImmGen, RVC)
├── tb/                         testbenches
├── tests/                      regression test baseline (expected.txt)
├── programs/                   directed scalar & multi-hart test generators
└── sw/                         firmware, binary-to-hex utilities, linker script
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
