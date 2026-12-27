<p align="center"><a href="https://or5.org"><img src="assets/or5-logo.png" alt="OR5 Labs" width="120"></a></p>

# MIST-EP3

**Multi-core (SMP) cluster of RV32IMAC harts**. Part of the OR5 Labs OR5 core family.

[![CI](https://github.com/OR5-LABS/mist_ep3/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/mist_ep3/actions/workflows/ci.yml)

> **Status: research prototype.** What has been tested is in [tests.md](../tests.md).

## Purpose

The family's multi-core building block: a hart designed to share one memory system with other harts.

| | |
|---|---|
| ISA | RV32IMAC_Zifencei, no CSRs, and custom synchronisation instructions |
| Specialty | Tiled multi-core with a shared memory system. |
| License | MIT |

## Microarchitecture

- Compact multi-cycle hart: `FETCH → DECODE → EXEC → {LOAD | STORE | AMO | MULDIV | bypass} → WB`.
- Drives the shared bus only in LOAD/STORE/AMO states, so an arbiter can grant one hart per cycle.
- A standard atomic is a read and a write on the bus. The arbiter gives the lock to the hart that it grants the read, and serves
  nobody else before the write. Custom atomics need one bus cycle.
- Every hart keeps its own `LR.W` reservation and watches the writes of the others; the reservations of `MLR` are in the SoC.

## Known limitations

- No caches or coherence protocol; harts share one bus.
- Each hart has its own instruction port, but stores do not change the instruction memory.

## Vendored dependencies

- Stateless datapath leaf cells from the OR5-era Three-SIPP-ESR (ALU, multiply/divide, register file, immediate generator and related packages) are vendored in `shared/three_sipp_esr/rtl/`. They are an older snapshot and are **not** kept in sync with [OR5-LABS/three_sipp_esr](https://github.com/OR5-LABS/three_sipp_esr).
- Common test programs, linker script and `bin2hex.py` from the OR5 tree are vendored in `shared/sw/`.

## The OR5 family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
