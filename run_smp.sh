#!/usr/bin/env bash
# run_smp.sh — random programs on 2, 3 and 4 harts against one golden memory (verif/smp). SEEDS=<n> programs each (default 40)
set -uo pipefail
cd "$(dirname "$0")"; mkdir -p sim
for h in 2 3 4; do bash verif/smp/run.sh sim/smp $h 1 "${SEEDS:-40}" 4000 > sim/smp$h.txt 2>&1 & done; wait
st=0; for h in 2 3 4; do head -1 sim/smp$h.txt; grep -q '^OK' sim/smp$h.txt && echo "SMP $h harts: PASS" || { echo "SMP $h harts: FAIL"; st=1; }; done; exit $st
