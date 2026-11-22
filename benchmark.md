# MIST-EP3 Core Benchmark Report

Cycle-accurate performance evaluation of the **MIST-EP3** (RV32IMA Multi-Core SMP Cluster) hart in Verilator simulation.

---

## Executive Summary

| Benchmark | Workload | Status | Cycles | Score |
| :--- | :--- | :---: | :---: | :---: |
| **CoreMark 1.0** | 10 iterations | **PASS** | 13,503,507 | **0.7405 CoreMark/MHz** |
| **Dhrystone 2.1** | 1,000 runs | **PASS** | 2,189,131 | **0.259 DMIPS/MHz** (CPI = 4.449) |

---

## Detailed Performance Analysis

### 1. CoreMark 1.0

- **Compiler:** `riscv64-unknown-elf-gcc (13.2.0) -march=rv32ima -mabi=ilp32 -O2`
- **Total Ticks:** 13,503,507 cycles across 10 iterations (1,350,350.7 cycles/iteration)
- **Validation:** All 4 validation checksums verified (`seedcrc=0xe9f5`, `crclist=0xe714`, `crcmatrix=0x1fd7`, `crcstate=0x8e3a`, `crcfinal=0xfcaf`).
- **CoreMark / MHz:** **0.7405**

### 2. Dhrystone 2.1

- **Execution:** 1,000 runs, non-register variables.
- **Cycles:** 2,189,131 cycles for 492,031 instructions retired.
- **Cycles Per Instruction (CPI):** **4.449**
- **Dhrystones / Second / MHz:** **456**
- **DMIPS / MHz:** **0.259** (VAX-11/780 baseline of 1,757 Dhrystones/second).

---

## Microarchitectural Analysis

- **Multi-Cycle Tile Execution:** Each hart is structured around an arbitrated multi-cycle state machine (`S_FETCH` → `S_EXEC` → `S_LOAD/STORE/AMO` → `S_WB`).
- **Shared Bus Serialization:** Harts request the shared memory bus only during load/store/atomic phases, allowing unhindered concurrent computation across independent execution paths.
- **Hardware Indivisible Atomics:** Supports both standard RISC-V A-extension (`LR.W`, `SC.W`, `AMO<OP>.W`) and custom-0 atomic primitives (`MTAS`, `MSWAP`, `MADD`, `MLR`, `MSC`) with hardware snooping reservation registers.

---

## Reproduction Commands

```bash
# Build Verilator model and execute full benchmark suite
make bench

# Or run benchmarks individually
make coremark
make dhrystone
```
