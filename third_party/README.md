# Vendored third-party sources

## `riscv-tests/`

Official RISC-V ISA unit tests, vendored unmodified from
[riscv-software-src/riscv-tests](https://github.com/riscv-software-src/riscv-tests)
at commit `34e6b6d1e7936b526075432fb730d89148623484`.

Only what MIST-EP3's `run_isa.sh` needs is vendored:

| Path | Contents |
|---|---|
| `isa/rv32ui/`, `isa/rv32um/`, `isa/rv32ua/` | the RV32 test entry points (42 + 8 + 10 files) |
| `isa/rv64ui/`, `isa/rv64ua/` | the shared test bodies those entry points `#include` |
| `isa/macros/scalar/test_macros.h` | the upstream `TEST_*` assertion macros |
| `LICENSE` | upstream license (3-clause BSD, Regents of the University of California) |

The test sources are **not** modified. What adapts them to MIST-EP3 lives outside
this directory:

- `isa/riscv_test.h` — MIST-EP3's bare-metal environment (`RVTEST_CODE_BEGIN`,
  `RVTEST_PASS`, `RVTEST_FAIL`, tohost at `0x2000_0000`).
- `isa/link.ld` — the memory layout used for each test image.
- `tb/tb_mist_ep3_isa.sv`, `run_isa.sh` — the testbench and the runner.
