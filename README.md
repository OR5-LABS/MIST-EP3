# Meru

**Multi-core (SMP) RV32IMA hart**. Part of the OR5 Labs AstraV core family.

[![CI](https://github.com/OR5-LABS/meru/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/meru/actions/workflows/ci.yml)

> **Status: research prototype.** It builds and passes its own self-checking simulations and the official riscv-tests suites listed under [Test status](#test-status). It has not been through riscv-arch-test (RISCOF), formal verification or silicon, and is not yet production-ready.

## Purpose

The family's multi-core building block: a hart designed to share one memory system with other harts.

| | |
|---|---|
| ISA | RV32IMA (RV32IM + the standard A atomics) plus Meru's custom-0 SMP-sync instructions. No CSRs: SYSTEM opcodes decode as no-ops — see [Known limitations](#known-limitations). |
| Specialty | Tiled multi-core with a shared memory system. |
| License | MIT |

## Microarchitecture

- Compact multi-cycle hart: `FETCH → EXEC → {LOAD | STORE | AMO | bypass} → WB`.
- Drives the shared bus only in LOAD/STORE/AMO states, so an arbiter can grant one hart per cycle.
- Includes a 4-hart SMP configuration (`build_smp4.sh`) with custom SMP-sync instructions.
- Standard RV32A: `LR.W`/`SC.W`/`AMO<op>.W` run as a two-beat read-modify-write on the shared bus. The hart holds the bus (`bus_lock`) across the pair so the sequence is indivisible, and the SoC snoops every committed write back into each hart so another hart's write to a reserved word makes the racing `SC.W` fail.

## Build and test

Requirements: Icarus Verilog 12, Python 3 (for `shared/sw/bin2hex.py`), and a RISC-V GCC. Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. On Ubuntu, `gcc-riscv64-unknown-elf` works once aliased to the `riscv-none-elf-` prefix (see `.github/workflows/ci.yml`).

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change

./run_isa.sh               # official riscv-tests: rv32ui + rv32um + rv32ua
./run_isa.sh rv32um        # one or more suites
./run_lrsc_std.sh          # standard lr.w/sc.w across 4 harts
./build_rvfi.sh            # RVFI checks + their negative control
./build_rvfi.sh neg        # the negative control on its own
```

`run_tests.sh` compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline, because most testbenches end with `$finish` and exit 0 even on failure. Every script also exits non-zero by itself when its testbench reports FAIL or TIMEOUT, when the build fails, or when no passing verdict is printed.

`build_rvfi.sh` runs the RVFI checker twice: once normally (must print `RVFI: PASS`) and once with a deliberately seeded order violation (`+NEG=1`), which the checker must catch. That second run is why the baseline for `build_rvfi.sh` records 2 expected FAIL lines: they come from the negative control, not from a failing check. `tb_meru_debug.sv` carries an equivalent negative control internally.

## Test status

Recorded in an Ubuntu 24.04 container (Icarus Verilog 12, GCC 13.2 for RISC-V) on 20 September 2026. `./run_tests.sh` reports `PASS` for all six scripts.

| Script | Exit | PASS lines | FAIL lines | What it runs |
|---|---|---|---|---|
| `build.sh` | 0 | 1 | 0 | 2-hart SMP smoke: custom atomics, mailbox, LR/SC edge cases |
| `build_rvfi.sh` | 0 | 1 | 2 | RVFI invariants on one hart + the seeded negative control (its 2 FAIL lines) |
| `build_smp4.sh` | 0 | 1 | 0 | 4 harts increment one counter with the custom MLR/MSC pair |
| `run_debug.sh` | 0 | 1 | 0 | Debug module: halt, abstract GPR read/write, resume |
| `run_isa.sh` | 0 | 59 | 0 | official riscv-tests, 59 passed / 0 failed / 1 skipped |
| `run_lrsc_std.sh` | 0 | 1 | 0 | 4 harts increment one counter with the standard `lr.w`/`sc.w` pair |

### Official riscv-tests

`./run_isa.sh` builds the upstream riscv-tests sources vendored in
[`third_party/riscv-tests/`](third_party/README.md) against Meru's own environment
(`isa/riscv_test.h`, `isa/link.ld`) and runs each one on a single-hart `meru_soc`
(`tb/tb_meru_isa.sv`), taking the verdict from the `tohost` word at `0x2000_0000`.

| Suite | Passed | Failed | Skipped |
|---|---|---|---|
| `rv32ui` | 41 | 0 | 1 |
| `rv32um` | 8 | 0 | 0 |
| `rv32ua` | 10 | 0 | 0 |
| **Total** | **59** | **0** | **1** |

Skipped, with the reason printed by the runner:

- `rv32ui-fence_i` — self-modifying code (Zifencei). The SoC's instruction port is a
  read-only fetch port into a separate IMEM, so a store cannot change the instruction
  stream.

`rv32ui-ma_data` passes: misaligned loads and stores are handled in hardware by a
two-beat access, not by a trap.

## Known limitations

- **No CSRs, traps or interrupts.** SYSTEM opcodes (`csrr*`, `ecall`, `mret`, `wfi`) decode as no-ops in `meru_core.sv` (`ebreak` too, except in the `RISCV_DEBUG` build, where it halts the hart into debug mode); there is no `mtvec`, no `mcause` and no exception path. Software reads its hart identity with the custom `MHART` instruction instead of `mhartid`, and an illegal instruction is silently ignored rather than trapped. The ISA-test environment in `isa/riscv_test.h` therefore installs no trap handler, and any test that needs one is reported as skipped by `run_isa.sh`.
- **No Zifencei / self-modifying code.** `fence.i` decodes as a no-op and the SoC's fetch port is read-only (see the skipped `rv32ui-fence_i` above).
- The official ISA tests run on a single hart (`NH=1`); multi-hart behavior is covered by `build.sh` (2 harts), `build_smp4.sh` and `run_lrsc_std.sh` (4 harts).
- No caches or coherence protocol; harts share one bus.
- The 32-bit `tohost` word is a plain MMIO store target, not the full riscv-tests HTIF protocol.
- No riscv-arch-test (RISCOF) results, riscv-formal proofs, coverage data, FPGA timing closure or ASIC results are published yet.

## Vendored dependencies

- Stateless datapath leaf cells from the AstraV-era Gandiva (ALU, multiply/divide, register file, immediate generator and related packages) are vendored in `shared/gandiva/rtl/`. They are an older snapshot and are **not** kept in sync with [OR5-LABS/gandiva](https://github.com/OR5-LABS/gandiva).
- Common test programs, linker script and `bin2hex.py` from the AstraV tree are vendored in `shared/sw/`.
- The official RISC-V ISA unit tests are vendored unmodified in `third_party/riscv-tests/` (upstream commit `34e6b6d`, BSD license); see [`third_party/README.md`](third_party/README.md).

## Design notes

The original author notes are in [`docs/design-notes.md`](docs/design-notes.md). They have not been re-verified; where they disagree with this README, this README and the tests are authoritative.

## The AstraV family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
