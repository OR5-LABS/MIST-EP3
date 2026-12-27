# Random multi-hart programs and architecture tests for MIST-EP3

Results are in `results/`, each with the commit it belongs to.

| Path | Purpose |
|---|---|
| `smp/` | Random programs on 2 to 4 harts. `check.cpp` repeats every bus access on one golden memory and compares every instruction of every hart |
| `tb/` | One hart with a 16 MB RAM and test devices, an ELF loader and an instruction trace. The bus is granted after a random number of cycles, and read data is valid only then |
| `act/run.sh` | Runs every compiled architecture test and counts the results |
| `riscv-tests/riscv_test.h` | Environment for the upstream `riscv-tests` without CSRs and traps |

```bash
verif/smp/run.sh $W/smp 4 1000 80 25000      # harts, first seed, seeds, instructions per hart
```

The RISC-V Architectural Certification Tests check themselves; their expected values come from the Sail
reference model. They are directed tests, not a full verification. The harts have no CSRs and no traps, so
only the unprivileged groups apply. The tests are compiled with the riscv-arch-test commit
`ff048d2af0f435591255c37d2cd07a2f4b2b7c26` for an RV32IMAC core with 16 MB of RAM at `0x8000_0000`; copy the groups `I`,
`M`, `Zmmul`, `Zaamo`, `Zalrsc`, `Zca` and `Zifencei` to one directory. `$W` is a work directory on a file system that can
execute files.

```bash
verif/tb/build.sh . $W/vt
verif/act/run.sh $W/vt/obj/vtop <directory with the ELF files> $W/results
```
