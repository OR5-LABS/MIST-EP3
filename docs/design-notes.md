# MIST-EP3 design notes

Each hart is the MIST-ES core with atomics (`shared/mist_es/rtl/mist_es_core.sv`) and `SMP` = 1. `rtl/mist_ep3_bus.sv` connects the
harts to one data memory. The instructions are described at the end of this document.

## Memory bus

| Cycle | Load | Store |
| :---: | :--- | :--- |
| 1 | The hart presents the request; it goes into the request register of the hart | the same |
| 2 | The bus picks a hart; the address goes to the memory | the same; the hart goes on in this cycle if it is picked |
| 3 | The hart takes the data | |

- **Registers first:** arbitration and the memory address start from the request registers, so the path from a hart to the memory
  ends at a register.
- **Order:** a hart presents nothing new before its last request is done, except directly after a store that is being done. So the
  accesses of a hart reach the memory in program order, and all harts see one order of all accesses.
- **Round robin:** the hart after the last winner is first.

## Atomics

1. The hart raises `bus_lock` and waits. The bus arbitrates it like a request.
2. When it wins, `bus_own` follows. From now on no other hart gets the memory.
3. `AMO`: read, compute, write. `LR`: read, and set the reservation. `SC`: look at the reservation and write in the same cycle.
4. The ownership ends when the lock has fallen and the last write is done.

The bus announces every write to all other harts (`snoop`), which end a reservation of that word. An `SC` decides only while its hart
owns the memory, so no write can come between the decision and its own write.

The custom instructions become the standard ones when they are fetched. `MTAS` keeps one more bit, which stores 1 instead of `rs2`.

## Clock cycles without waiting for other harts

| Instruction | Clock cycles |
| :--- | :---: |
| Most | 2 |
| Load / store | 4 / 2 |
| Multiply | 4 |
| `LR` / `SC` / `AMO` | 6 / 4 / 8 |

## Synchronisation instructions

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

## Memory interface

- Synchronous: address in one cycle, data in the next. The data memory must take one access in every cycle.
- An instruction memory port must hold its output until the next `imem_en`, as block RAM does.
- A load of a hart takes one cycle more than in a single core, and more while other harts are served first. A store costs nothing
  extra if the memory is free.

## Memory map of the test SoC

The parameter `RESET_PC` is the reset address of all harts; the SoC sets the other addresses. The small SoC for the tests,
`rtl/mist_ep3_soc.sv`, uses these:

| Address | Description |
| :--- | :--- |
| `0x0000_0000` | Program memory, 32 KB, for instruction fetch |
| `0x1000_0004` | Number of harts |
| `0x1000_0008` | Mailbox; a write sets the flag, a read clears it |
| `0x1000_000C` | Bit 0: mailbox full; a write clears it |
| `0x2000_0000` | `tohost`: end of a test |
| `0x8000_0000` | Shared data memory, 32 KB |

The mailbox holds one message. Several senders or receivers share it with a lock.
