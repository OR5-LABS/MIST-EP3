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

An **RV32IMAC** multi-core node with 2 to 4 harts on one shared data memory.

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zifencei_Zicntr` and custom synchronisation instructions |
| **Harts** | 2 to 4 (parameter `NH`), each a multi-cycle core with its own CSRs, traps, interrupts and debug port |
| **Shared memory** | One data memory port, one access in every cycle, round robin |
| **Atomics** | RV32A (`LR.W`, `SC.W`, `AMO<op>.W`) and the custom instructions `MTAS`, `MSWAP`, `MADD`, `MLR`, `MSC` |
| **Memory order** | Aligned accesses of all harts take effect one after the other (sequential consistency) |
| **Privilege Modes** | Machine (M) |
| **Interrupts** | Machine timer, software and external, separate for each hart |
| **Bus Interfaces** | One instruction port for each hart, one shared data port, for synchronous memories |
| **Debug** | Debug port of each hart: halt, resume, single step, register and CSR access |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Atomics own the memory:** from the read of an atomic to its write no other hart has access; this is proved for 2, 3 and 4 harts
- **Reservations:** every write of another hart to the reserved word ends the reservation
- **Fair:** no hart is overtaken twice by the same other hart
- **Traps:** instructions that do not exist and misaligned atomics trap; other misaligned loads and stores complete in hardware as
  two accesses, and other harts can access the memory in between
- **Plain SystemVerilog** without proprietary IP

---

## Performance

Measured on a Digilent Arty A7-100T with 4 harts, code and data in on-chip block RAM, GCC 14.2.0. CoreMark uses the unmodified EEMBC sources and runs for more than 10 seconds; on 4 harts each hart runs its own copy. Dhrystone is built without inlining.

| Benchmark | Harts in use | 100 MHz |
| :--- | :---: | :---: |
| CoreMark, `rv32im` | 4 | **652.1 CoreMark**, 6.520 CoreMark/MHz |
| CoreMark, `rv32im` | 1 | 168.4 CoreMark, 1.683 CoreMark/MHz |
| Dhrystone 2.1 | 1 | 68.6 DMIPS, 0.686 DMIPS/MHz |

Board logs and the steps to reproduce the scores: [fpga/arty_bench/](fpga/arty_bench/).

---

## FPGA Implementation

Four harts and the memory bus, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1` (slowest speed grade).

| | |
| :--- | :---: |
| Clock (timing met) | 100 MHz |
| LUTs | 8,591 |
| Registers | 3,535 |
| DSP blocks | 16 |

---

## Verification

| Method | Result |
| :--- | :--- |
| Formal proof for 2, 3 and 4 harts: atomics are not interrupted, accesses arrive once, unchanged and in order, no hart starves | proved |
| Random programs on 2, 3 and 4 harts, checked against one golden memory | 180,000,104 instructions, 0 errors |
| Random programs with interrupts compared with Spike, one hart beside a second one on the same memory | 8,000,000 instructions, 0 differences |
| RISC-V architecture tests (`riscv-arch-test`, Sail reference), one hart | **145 / 145** |
| Upstream `riscv-tests` for RV32IMAC and machine mode, one hart | 76 / 78; the others test triggers and memory protection |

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
./build.sh          # directed programs on 2 and 4 harts
./run_smp.sh        # random programs on 2, 3 and 4 harts
./run_debug.sh      # debug port
./run_negative.sh   # negative controls: bugs put in on purpose must be found
./run_tests.sh      # all of these, checked against tests/expected.txt
```

---

## Synchronisation Instructions

R-type, opcode custom-0 (`0x0B`), `funct7` = 0. They do the same as the standard instructions beside them and share their reservation.

| funct3 | Instruction | Operation | Same as |
| :---: | :--- | :--- | :--- |
| `0x0` | `MTAS rd, (rs1)` | `rd = mem[rs1]; mem[rs1] = 1` | `AMOSWAP.W` with 1 |
| `0x1` | `MSWAP rd, rs2, (rs1)` | `rd = mem[rs1]; mem[rs1] = rs2` | `AMOSWAP.W` |
| `0x2` | `MADD rd, rs2, (rs1)` | `rd = mem[rs1]; mem[rs1] = rd + rs2` | `AMOADD.W` |
| `0x3` | `MLR rd, (rs1)` | `rd = mem[rs1]`, reserve the word; `rs2` must be `x0` | `LR.W` |
| `0x4` | `MHART rd` | `rd` = number of the hart; `rs1` and `rs2` must be `x0` | `CSRR rd, mhartid` |
| `0x5` | `MSC rd, rs2, (rs1)` | with a valid reservation `mem[rs1] = rs2; rd = 0`, else `rd = 1` | `SC.W` |

All other codes are illegal instructions. Every store, atomic, trap and interrupt of a hart ends its own reservation.

### Memory Interface

- Synchronous: address in one cycle, data in the next. The data memory takes one access in every cycle and has no wait input.
- An instruction memory port must hold its output until the next `imem_en`, as block RAM does.
- A load of a hart takes one cycle more than in a single core, and more while other harts are served first. A store costs nothing
  extra if the memory is free.

### Memory Map

The harts have no fixed addresses except the reset address (parameter `RESET_PC`), the same for all. The small SoC for the tests,
`rtl/mist_ep3_soc.sv`, uses these:

| Address | Description |
| :--- | :--- |
| `0x0000_0000` | Program memory, 32 KB, for instructions only |
| `0x1000_0004` | Number of harts |
| `0x1000_0008` | Mailbox; a write sets the flag, a read clears it |
| `0x1000_000C` | Bit 0: mailbox full; a write clears it |
| `0x2000_0000` | `tohost`: end of a test |
| `0x8000_0000` | Shared data memory, 32 KB |

The mailbox holds one message and does not protect it: with several senders or receivers, use a lock.

---

## Repository Layout

```
MIST-EP3/
├── rtl/
│   ├── mist_ep3_core.sv        harts and memory bus, connected
│   ├── mist_ep3_bus.sv         requests of the harts, round robin, ownership for atomics
│   ├── mist_ep3_soc.sv         small SoC with memories and a mailbox, for the tests
│   └── files.sh                list of the RTL files, for the scripts
├── shared/mist_es/rtl/         the MIST-ES scalar core; SMP = 1 for several harts
├── fpga/arty_bench/            CoreMark and Dhrystone on the Arty A7-100T, with results
├── programs/                   directed test programs
├── tb/                         testbenches
├── tests/                      expected results of the regression, formal proof
└── verif/                      random multi-hart programs, architecture tests, comparison with Spike
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
