#!/usr/bin/env python3
"""Parse benchmark logs and generate markdown report for MIST-EP2."""

import argparse
import os
import re
import sys
from datetime import datetime
from pathlib import Path

def parse_coremark(log_path):
    if not os.path.exists(log_path):
        return None
    with open(log_path, "r", errors="ignore") as f:
        content = f.read()

    ticks_m = re.search(r"Total ticks\s*:\s*(\d+)", content)
    iters_m = re.search(r"Iterations\s*:\s*(\d+)", content)
    valid_m = "Correct operation validated" in content
    cycles = int(ticks_m.group(1)) if ticks_m else None
    iters = int(iters_m.group(1)) if iters_m else None

    score = None
    if cycles and iters:
        score = (iters * 1000000.0) / cycles

    return {
        "status": "PASS" if valid_m else "FAIL",
        "cycles": cycles,
        "iterations": iters,
        "score": score
    }

def parse_dhrystone(log_path):
    if not os.path.exists(log_path):
        return None
    with open(log_path, "r", errors="ignore") as f:
        content = f.read()

    runs_m = re.search(r"Number_Of_Runs:\s*(\d+)", content)
    cycles_m = re.search(r"CYCLES:(\d+)", content) or re.search(r"User_Time:\s*(\d+)\s*cycles", content)
    dmips_m = re.search(r"DMIPS_Per_MHz:\s*([\d\.]+)", content)
    cpi_m = re.search(r"Cycles_Per_Instruction:\s*([\d\.]+)", content)
    valid_m = "RESULT:PASS" in content or "Execution ends" in content

    return {
        "status": "PASS" if valid_m else "FAIL",
        "runs": int(runs_m.group(1)) if runs_m else None,
        "cycles": int(cycles_m.group(1)) if cycles_m else None,
        "dmips_per_mhz": float(dmips_m.group(1)) if dmips_m else None,
        "cpi": float(cpi_m.group(1)) if cpi_m else None
    }

def main():
    parser = argparse.ArgumentParser(description="Generate MIST-EP3 benchmark report")
    parser.add_argument("--results-dir", default="./results/mist_ep3", help="Path to results directory")
    parser.add_argument("--iterations", type=int, default=10, help="CoreMark iterations")
    args = parser.parse_args()

    results_dir = Path(args.results_dir)
    cm_log = results_dir / "coremark.log"
    dh_log = results_dir / "dhrystone.log"

    cm = parse_coremark(cm_log)
    dh = parse_dhrystone(dh_log)

    report_path = results_dir / "report.md"
    with open(report_path, "w") as f:
        f.write("# MIST-EP3 Core Benchmark Results\n\n")
        f.write(f"Generated: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}  \n")
        f.write("Simulator: **Verilator** (cycle-accurate)  \n")
        f.write("Target Core: **MIST-EP3** (RV32IMA Multi-Core SMP Cluster)  \n\n")

        f.write("## Summary\n\n")
        f.write("| Benchmark | Workload | Status | Cycles | Score |\n")
        f.write("| :--- | :--- | :---: | :---: | :---: |\n")

        if cm and cm["cycles"]:
            f.write(f"| **CoreMark** | {cm['iterations']} iters | {cm['status']} | {cm['cycles']:,} | **{cm['score']:.4f}** CoreMark/MHz |\n")
        else:
            f.write("| **CoreMark** | 10 iters | N/A | N/A | N/A |\n")

        if dh and dh["cycles"]:
            cpi_str = f" (CPI={dh['cpi']:.3f})" if dh['cpi'] else ""
            f.write(f"| **Dhrystone 2.1** | {dh['runs']} runs | {dh['status']} | {dh['cycles']:,} | **{dh['dmips_per_mhz']:.3f}** DMIPS/MHz{cpi_str} |\n")
        else:
            f.write("| **Dhrystone 2.1** | 1000 runs | N/A | N/A | N/A |\n")

        f.write("\n## Performance Details\n\n")
        f.write("- **Core Architecture:** Multi-Cycle FSM (Deterministic, Non-Pipelined)\n")
        f.write("- **ISA Extensions:** RV32IMA (Base Integer + Iterative Mul/Div + Standard Atomics)\n")
        f.write("- **Multi-Core Capability:** Multi-hart SMP arbiter, hardware atomics, LR/SC reservation\n")
        f.write("- **Memory Interface:** Zero-latency tightly-coupled Harvard memories (64 KB IMEM, 64 KB DRAM)\n\n")
        f.write("---\n*Benchmark report generated automatically by MIST-EP3 evaluation suite.*\n")

    print(f"[REPORT] Written to {report_path}")

if __name__ == "__main__":
    main()
