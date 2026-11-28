# RISC-V Architecture Test: MIST-EP3

Runs the official riscv-arch-test suite, tag 2.7.4 (legacy framework with
in-repo reference signatures), against hart 0 of MIST-EP3.
The suite and its reference signatures are used unmodified; only the files in
this directory and `tb/tb_mist_ep3_arch.sv` are core specific.

## Run

    ./build.sh arch        # build the simulator and run all suites
    make arch              # same, via the top-level Makefile
    python3 arch-test/run_arch_test.py --suite C   # one suite (simulator must be built)

The runner uses `arch-test/riscv-arch-test` if it exists (for example a
symlink to a local checkout of the 2.7.4 tag) and otherwise runs
`git clone --branch 2.7.4` of the upstream repository. It needs
`riscv-none-elf-gcc` (or another riscv GCC with Zicsr support) and Verilator.
`arch-test/build/`, `riscv-arch-test`, `riscv-test-suite` and `riscv-test-env`
are git-ignored.

## Configuration tested

`mist_ep3_soc` is instantiated with `NH=1` (a single hart, hart 0, as in
`tb_mist_ep3_isa.sv`), `RESET_PC = 0x8000_0000`, and 2 MB IMEM and DRAM. The
same flat image is loaded into both memories: code is fetched from IMEM, loads
and stores hit the DRAM copy at the same address (IMEM aliases the low address
bits). Tests are single-threaded, so the multi-hart configurations (2 and 4
harts) are not exercised. Signature words are read from DRAM when the test
stores to tohost (0x2000_0000). Suites: I, M, C, Zifencei. The privilege suite
is not run: the hart has no CSRs, mtvec or trap machinery (SYSTEM opcode is a
NOP).

## Result

74 tests in the selected suites, 72 run, 72 passed, 0 failed, 2 skipped.

Skipped:

| Test | Reason |
|---|---|
| C/cebreak-01 | Checks the breakpoint trap taken by `c.ebreak` (mtvec/mepc/mcause). `mist_ep3_core` treats the SYSTEM opcode as a NOP (no CSRs), so no trap can occur. |
| Zifencei/Fencei | Self-modifying code. `mist_ep3_soc` fetches from a read-only IMEM array that stores cannot change (the same reason `run_isa.sh` skips rv32ui/fence_i). The core itself was not tested for fence.i behaviour. |

## Not covered by this suite version

riscv-arch-test 2.7.4 has rv32i_m suites I, M, C, F, K, Zifencei and privilege
only. There is no A (atomics) suite and no B/Zb* suite, so those extensions are
not covered here. The A extension is implemented by the hart (LR/SC/AMO) but has no suite in this version. The custom SMP-sync instructions and multi-hart behaviour are outside the scope of this suite.
