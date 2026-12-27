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
| **ISA** | `RV32IMAC_Zifencei`, no CSRs, and custom synchronisation instructions |
| **Microarchitecture** | Multi-cycle FSM tile (`FETCH` → `DECODE` → `EXEC` → `LOAD/STORE/AMO` → `WB`) |
| **Multi-Core Topology** | 2 to 4 equal harts on one memory port with round-robin arbitration |
| **Atomics** | Standard RV32A (`LR.W`, `SC.W`, `AMO<OP>.W`) + Custom-0 (`MTAS`, `MSWAP`, `MADD`, `MLR`, `MSC`) |
| **Reservations** | Every write of another hart to the reserved word ends the reservation |
| **Memory order** | Aligned accesses of all harts take effect one after the other (sequential consistency) |
| **Inter-Hart Mailbox** | 1-word mailbox with a pending flag |
| **Privilege Modes** | Machine (M) |
| **Bus Interfaces** | Instruction memory (32 KB) with one port per hart; shared data memory (32 KB); read data in the same cycle |
| **Debug** | Simple debug port (`-DRISCV_DEBUG`): halt, resume, register access |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Low bus contention:** a hart requests the shared bus only for loads, stores and atomics
- **Indivisible atomics:** a two-beat read-modify-write with the bus locked
- **Bounded waiting:** with N harts, a request waits at most 2 (N − 1) cycles for the bus
- **Fault report:** an instruction that is not implemented, or a misaligned atomic, has no effect and is reported on output signals; the hart continues
- **Misaligned loads and stores** complete in hardware as two memory accesses; other harts can access the memory in between
- **Plain SystemVerilog** without proprietary IP

---

## Verification

| Method | Result |
| :--- | :--- |
| Formal proof for 2, 3 and 4 harts: atomics are not interrupted, reservations, waiting time | proved |
| Random programs on 2, 3 and 4 harts, checked against one golden memory | 19,000,020 instructions, 0 errors |
| RISC-V architecture tests (`riscv-arch-test`, Sail reference), unprivileged | **89 / 89** |
| Upstream `riscv-tests` for RV32IMAC | 62 / 62 |

Details: [tests.md](tests.md).

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation |
| **Python** | 3.10 or later | Test-program builders |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling test programs |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

```bash
./build.sh            # 2-hart SMP smoke test
./build_smp4.sh       # 4-hart custom MLR/MSC stress test
./run_lrsc_std.sh     # 4-hart standard lr.w/sc.w stress test
./run_rules.sh        # 4 harts: all atomics under contention, rules, fault report
./run_debug.sh        # debug port test
./build_rvfi.sh       # retirement trace
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

---

## SMP & Custom-0 Atomics Instruction Set

All custom SMP instructions use the RISC-V custom-0 major opcode (`0x0B`).

| funct3 | Mnemonic | Operation | Description |
| :---: | :--- | :--- | :--- |
| `0x0` | `MTAS rd, (rs1)` | `rd = mem[rs1]; mem[rs1] = 1` | Atomic test-and-set |
| `0x1` | `MSWAP rd, rs2, (rs1)` | `rd = mem[rs1]; mem[rs1] = rs2` | Atomic swap |
| `0x2` | `MADD rd, rs2, (rs1)` | `rd = mem[rs1]; mem[rs1] += rs2` | Atomic fetch-and-add |
| `0x3` | `MLR rd, (rs1)` | `rd = mem[rs1]; arm_resv(rs1)` | Load and reserve the word |
| `0x4` | `MHART rd` | `rd = HART_ID` | Number of the hart |
| `0x5` | `MSC rd, rs2, (rs1)` | `if valid: mem[rs1]=rs2, rd=0; else rd=1` | Store if the reservation of `MLR` still holds |

These instructions take one bus cycle and work on the shared data memory; elsewhere they read zero and
write nothing. The address must be a multiple of 4. `LR.W` pairs with `SC.W`, and `MLR` with `MSC`; the two
kinds of reservation are separate. A store or atomic of another hart to the word ends both.

### Memory Map

| Address Range | Size | Access | Description |
| :--- | :---: | :---: | :--- |
| `0x0000_0000 – 0x0000_7FFF` | 32 KB | fetch | Instruction memory, the same for all harts |
| `0x1000_0004` | 4 B | R | Number of harts |
| `0x1000_0008` | 4 B | R/W | Mailbox; a write sets the pending flag, a read clears it |
| `0x1000_000C` | 4 B | R/W | Bit 0: pending flag; a write clears it |
| `0x2000_0000` | 4 B | W | `tohost`, for simulation |
| `0x8000_0000 – 0x8000_7FFF` | 32 KB | R/W | Shared data memory |

The mailbox holds one message and does not protect it: with several senders or receivers, use a lock.
All harts start at address 0 after reset; `MHART` tells them apart.

### Faults

The harts have no trap handler. An instruction that faults changes nothing, and the hart continues with
the next one. `fault_valid` (one bit per hart), `fault_cause` and `fault_pc` report it for one clock cycle.

| Cause | Meaning |
| :---: | :--- |
| 2 | Instruction not implemented |
| 3, 11 | `EBREAK` (with the debug port it halts the hart instead), `ECALL` |
| 4, 6 | Misaligned `LR` or `MLR`, other misaligned atomic |

---

## Repository Layout

```
MIST-EP3/
├── rtl/
│   ├── mist_ep3_core.sv        RV32IMAC multi-cycle tiled hart
│   └── mist_ep3_soc.sv         SMP SoC with multi-hart arbiter & atomics
├── shared/                     shared leaf cells (ALU, MulDiv, RegFile, ImmGen, RVC)
├── tb/                         testbenches
├── tests/                      regression list (expected.txt), formal proof
├── verif/                      random multi-hart programs, architecture tests: set-up and results
├── programs/                   directed programs for one and several harts
└── sw/                         binary-to-hex utility
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
