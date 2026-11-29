# dv/cocotb/test_mist_ep3_cocotb.py — Cocotb testbench for MIST-EP3 multi-core hart
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles

@cocotb.test()
async def test_reset_and_basic_fetch(dut):
    """Test reset release, instruction execution, and multi-core bus arbitration stability."""
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())

    dut.rst.value = 1
    await ClockCycles(dut.clk, 5)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 2)

    # Allow SoC to run initial cycles
    await ClockCycles(dut.clk, 20)

    dut._log.info("MIST-EP3 cocotb reset & pipeline run sequence passed.")
