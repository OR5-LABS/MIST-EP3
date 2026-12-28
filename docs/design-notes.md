# MIST-EP3 design notes

Each hart is the MIST-ES core with atomics (`shared/mist_es/rtl/mist_es_core.sv`) and `SMP` = 1. `rtl/mist_ep3_bus.sv` connects the
harts to one data memory. The instructions are described in the [README](../README.md).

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
| Load / store | @@CL@@ / @@CS@@ |
| Multiply | 4 |
| `LR` / `SC` / `AMO` | @@CLR@@ / @@CSC@@ / @@CAMO@@ |
