<div align="center">

# MIST-EP3

**Two to four multi-cycle RV32IMAC harts on one shared data memory, for parallel software on FPGAs**

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC%20%C3%97%202%20to%204%20harts-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Pipeline-Multi--cycle-purple" alt="Pipeline"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-6.52%20%284%20harts%29-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-0.69%20%281%20hart%29-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-100%20MHz-0969da" alt="Artix-7 clock"/>
  <a href="https://github.com/OR5-LABS/MIST-EP3/actions/workflows/ci.yml"><img src="https://github.com/OR5-LABS/MIST-EP3/actions/workflows/ci.yml/badge.svg" alt="CI"/></a>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="or5.org"/></a>
</p>

</div>

![Block diagram of MIST-EP3: four harts, memory bus with request registers, round robin and ownership, shared data memory](diagram.svg)

## Overview

MIST-EP3 connects 2 to 4 harts to one data memory. A round-robin bus serves one access in every cycle, and a hart that executes an atomic instruction owns the memory from its read to its write. Each hart has its own CSRs, traps, interrupts and debug port.

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zifencei`, counters `cycle` and `instret`, custom synchronisation instructions |
| **Microarchitecture** | 2 to 4 multi-cycle harts (parameter `NH`) |
| **Shared memory** | One data port, one access in every cycle, round robin |
| **Atomics** | `LR.W`, `SC.W`, `AMO<op>.W`; custom `MTAS`, `MSWAP`, `MADD`, `MLR`, `MSC` |
| **Memory order** | Sequential consistency for aligned accesses, checked with random programs |
| **Privilege modes** | Machine (M) |
| **Interrupts** | Machine timer, software and external, separate for each hart |
| **Memory interface** | One instruction port for each hart, one shared data port, for synchronous memories |
| **Debug** | Debug port of each hart for an external debug module: halt, resume, single step, register and CSR access |
| **Target FPGA** | Digilent Arty A7-100T |

## Features

- **Atomics own the memory:** other harts wait from the read of an atomic to its write; proved for one hart and for the bus with 2, 3 and 4 harts
- **Reservations:** a write of another hart to the reserved word ends the reservation
- **Fair bus:** no waiting hart is overtaken twice by the same other hart (proved)
- **Custom synchronisation instructions:** test-and-set, swap, fetch-and-add, hart number
- **Precise traps** for undefined instructions and misaligned atomics
- **Misaligned loads and stores** complete in hardware as two accesses
- **Plain SystemVerilog** without proprietary IP

## Performance

Measured on a Digilent Arty A7-100T, program and data in block RAM, GCC 14.2.0, `rv32im`, unmodified EEMBC CoreMark sources. On 4 harts each hart runs its own copy of CoreMark.

| Benchmark | Harts | 100 MHz | Per MHz |
| :--- | :---: | :---: | :---: |
| CoreMark | 4 | **652.1** | 6.521 |
| CoreMark | 1 | 168.4 | 1.684 |
| Dhrystone 2.1 | 1 | 68.7 DMIPS | 0.687 |

Steps to repeat the runs: [fpga/arty_bench/](fpga/arty_bench/README.md).

## FPGA Implementation

Four harts and the memory bus, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1`.

| | |
| :--- | :---: |
| Clock (timing met) | 100 MHz |
| LUTs | 8,591 |
| Registers | 3,535 |
| DSP blocks | 16 |
| Block RAM | 0 |

## Verification

| Method | Result |
| :--- | :--- |
| Formal proof by induction: atomics, bus order and fairness; one hart, bus with 2, 3 and 4 harts | proved |
| Random programs on 2, 3 and 4 harts against one golden memory | 180,000,104 instructions, 0 errors |
| Random programs with interrupts against Spike, one hart | 8,000,000 instructions, 0 differences |
| RISC-V architecture tests (Sail reference), one hart | **145 / 145** |
| Upstream `riscv-tests`, one hart | 76 / 78 |

Full report: [tests.md](tests.md).

## Getting Started

### Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.020 or later | RTL simulation |
| **RISC-V GCC** | 13.2 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Test programs |
| **Python** | 3.10 or later | Conversion of the test programs |

Set `RISCV_TC=/path/to/toolchain/bin` if the RISC-V compiler is not on `PATH`.

### Build and test

```bash
./build.sh            # directed programs on 2 and 4 harts
./run_smp.sh          # random programs on 2, 3 and 4 harts
./run_debug.sh        # debug port
./run_negative.sh     # negative controls
./run_tests.sh        # all test scripts against tests/expected.txt
```

## Synchronisation Instructions

R-type, opcode custom-0 (`0x0B`), `funct7` = 0.

| funct3 | Instruction | Operation | Same as |
| :---: | :--- | :--- | :--- |
| `0x0` | `MTAS rd, (rs1)` | test and set | `AMOSWAP.W` with 1 |
| `0x1` | `MSWAP rd, rs2, (rs1)` | swap | `AMOSWAP.W` |
| `0x2` | `MADD rd, rs2, (rs1)` | fetch and add | `AMOADD.W` |
| `0x3` | `MLR rd, (rs1)` | load, reserve | `LR.W` |
| `0x4` | `MHART rd` | number of the hart | `CSRR rd, mhartid` |
| `0x5` | `MSC rd, rs2, (rs1)` | conditional store | `SC.W` |

The data memory takes one access in every cycle; each instruction memory port holds its output until the next `imem_en`. Parameters: `NH`
(2 to 4 harts) and `RESET_PC`. Rules, cycles and memory map: [docs/design-notes.md](docs/design-notes.md).

## Repository Layout

```
MIST-EP3/
├── rtl/
│   ├── mist_ep3_core.sv        harts and memory bus, connected
│   ├── mist_ep3_bus.sv         requests of the harts, round robin, ownership for atomics
│   ├── mist_ep3_soc.sv         small SoC with memories and a mailbox, for the tests
│   └── files.sh                list of the RTL files, for the scripts
├── shared/mist_es/rtl/         the MIST-ES scalar core; SMP = 1 for several harts
├── fpga/arty_bench/            CoreMark and Dhrystone on the Arty A7-100T
├── programs/                   directed test programs
├── tb/                         testbenches
├── tests/                      expected results of the regression, formal proof
└── verif/                      random multi-hart programs, architecture tests, comparison with Spike
```

## Documentation

- [tests.md](tests.md): tests and results
- [docs/design-notes.md](docs/design-notes.md): bus, atomics, cycles, synchronisation instructions, memory interface and map
- [verif/README.md](verif/README.md): set-up of the reference models
- [fpga/arty_bench/README.md](fpga/arty_bench/README.md): benchmark design for the Arty A7-100T

## License

Released under the [MIT License](LICENSE).
