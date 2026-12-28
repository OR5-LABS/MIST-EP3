# Verification of MIST-EP3 against reference models

Three set-ups: random programs on several harts; the RISC-V Architectural Certification Tests, whose expected values come from the Sail reference model, and
random programs that run on the core and on Spike at the same time. The tests are directed tests, not a full verification.
Results are in `results/`, with the commit they belong to.

| Path | Purpose |
|---|---|
| `tb/` | Hart 0 beside a second hart (`one_hart.sv`), with a 16 MB RAM and test devices, an ELF loader and an instruction trace |
| `act/mkconfig.py` | Describes the core to the test suite: the list of its architectural choices |
| `act/run.sh` | Runs every compiled test and counts the results |
| `smp/` | Random programs on 2, 3 and 4 harts, checked against one golden memory; `run_smp.sh` uses them |
| `spike/` | Random programs with interrupts on the core and on Spike, compared after every instruction, alone and beside a hart that uses the memory |

The suite itself is not copied here. Needed: riscv-arch-test `ff048d2af0f435591255c37d2cd07a2f4b2b7c26` with its Python
packages in an active virtual environment, the Sail RISC-V model 0.17.1, GCC 15 and Verilator. `$W` is a work directory on
a file system that can execute files, `$ACT` the riscv-arch-test checkout.

```bash
verif/tb/build.sh . $W/vt
python3 verif/act/mkconfig.py $ACT $W/cfg 0 <gcc prefix> <sail_riscv_sim>
(cd $ACT && CONFIG_FILES=$W/cfg/test_config.yaml WORKDIR=$W/actwork make)
verif/act/run.sh $W/vt/obj/vtop $W/actwork/mist-ep3/elfs $W/results
```

Spike runs hart 0. For the custom instructions it executes the standard ones that do the same. In the second run hart 1 loads from
the same memory all the time, so that hart 0 has to wait.

Comparison with Spike (`7d673bdd2582a39e39d128167c80d0e068124f5d`, built as static libraries):

```bash
verif/spike/run.sh $SPIKE $SPIKE/build $W/spike 1000 500 8000
```

Several harts, from the root of the repository:

```bash
verif/smp/run.sh $W/smp 4 1000 250 20000      # harts, first seed, programs, instructions for each hart
```
