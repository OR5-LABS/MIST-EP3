// ============================================================================
// isa/riscv_test.h — bare-metal environment that lets the OFFICIAL riscv-tests
// (third_party/riscv-tests) run on the Meru SoC.
//
// Meru's hart has no CSR file, no trap vector and no exception support (SYSTEM
// opcodes decode as no-ops — see rtl/meru_core.sv), so this environment does
// NOT write mtvec and does NOT install a trap handler: there is nothing to
// trap to.  Any test whose PASS/FAIL decision needs a trap is listed as skipped
// by run_isa.sh instead of being run with a fake handler.
//
// Memory model (see rtl/meru_soc.sv and isa/link.ld):
//   * The whole image is linked contiguously at 0x8000_0000 and loaded into
//     BOTH the SoC's fetch IMEM and its shared DRAM, so code fetches and data
//     accesses at the same address see the same bytes at reset.
//   * tohost is the MMIO word at 0x2000_0000.  PASS writes 1; FAIL writes
//     (TESTNUM << 1) | 1, exactly as the upstream p-environment does.
// ============================================================================
#ifndef _ENV_MERU_TEST_H
#define _ENV_MERU_TEST_H

#define TESTNUM gp

#define MERU_TOHOST 0x20000000

// ISA selector tokens used as bare leading statements in the test bodies.
// Meru always executes in machine mode, which can run the U/M test code, so
// they expand to nothing.
#define RVTEST_RV32U
#define RVTEST_RV64U
#define RVTEST_RV32M
#define RVTEST_RV64M
#define RVTEST_RV32S
#define RVTEST_RV64S
#define RVTEST_RV32UF
#define RVTEST_RV64UF

#define RVTEST_CODE_BEGIN          \
        .section .text.init;       \
        .align 6;                  \
        .globl _start;             \
_start:

#define RVTEST_CODE_END

#define RVTEST_PASS                \
        li   t1, MERU_TOHOST;      \
        li   t2, 1;                \
        sw   t2, 0(t1);            \
1:      j    1b;

#define RVTEST_FAIL                \
        li   t1, MERU_TOHOST;      \
        slli t2, TESTNUM, 1;       \
        ori  t2, t2, 1;            \
        sw   t2, 0(t1);            \
1:      j    1b;

#define RVTEST_DATA_BEGIN .align 4; .global begin_signature; begin_signature:
#define RVTEST_DATA_END   .align 4; .global end_signature;   end_signature:

#endif
