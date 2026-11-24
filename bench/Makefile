###############################################################################
# bench/Makefile — MIST-EP3 benchmark suite (CoreMark, Dhrystone)
###############################################################################

SHELL := /bin/bash
.DEFAULT_GOAL := all

# ---- Directories ------------------------------------------------------------
BENCH_DIR   := .
ROOT_DIR    := ..
RTL_DIR     := $(ROOT_DIR)/rtl
SHARED_RTL  := $(ROOT_DIR)/shared/three_sipp_esr/rtl

BUILD_DIR   := $(BENCH_DIR)/build
V_BUILD_DIR := $(BUILD_DIR)/verilator
SIM_DIR     := $(ROOT_DIR)/sim
RESULTS_DIR := $(BENCH_DIR)/results
MIST_EP3_RESULTS := $(RESULTS_DIR)/mist_ep3

COREMARK_SRC := $(BENCH_DIR)/coremark/upstream

# ---- Toolchain detection ----------------------------------------------------
VERILATOR ?= verilator
CXX       ?= g++

# Auto-detect RISC-V GCC
ifeq ($(RISCV_GCC),)
  RISCV_GCC := $(firstword \
    $(wildcard $(RISCV_TC)/riscv-none-elf-gcc) \
    $(shell command -v riscv-none-elf-gcc      2>/dev/null) \
    $(shell command -v riscv64-unknown-elf-gcc 2>/dev/null) \
    $(shell command -v riscv64-elf-gcc         2>/dev/null) \
    $(shell command -v riscv32-unknown-elf-gcc 2>/dev/null) \
    NOTFOUND)
endif

ifneq ($(filter-out NOTFOUND,$(RISCV_GCC)),)
  GCC_PREFIX := $(patsubst %gcc,%,$(RISCV_GCC))
  OBJCOPY    := $(GCC_PREFIX)objcopy
  OBJDUMP    := $(GCC_PREFIX)objdump
  SIZE       := $(GCC_PREFIX)size
else
  $(error No RISC-V GCC found. Set RISCV_GCC= or add riscv64-unknown-elf-gcc to PATH)
endif

# ---- Compiler flags ---------------------------------------------------------
ARCH_FLAGS    := -march=rv32ima -mabi=ilp32
COMMON_CFLAGS := $(ARCH_FLAGS) \
                 -O2 \
                 -ffreestanding \
                 -ffunction-sections \
                 -fdata-sections \
                 -fno-builtin \
                 -fno-common \
                 -Wall \
                 -nostdlib \
                 -nostartfiles

LDFLAGS       := -T $(BENCH_DIR)/common/bench.ld \
                 -Wl,--gc-sections \
                 -Wl,-Map=$(@:.elf=.map)

COMMON_SRCS   := $(BENCH_DIR)/common/syscalls.c \
                 $(BENCH_DIR)/common/printf.c

COMMON_INC    := -I$(BENCH_DIR)/common

CRT0          := $(BENCH_DIR)/common/crt0.S

ITERATIONS    ?= 10
NUM_RUNS      ?= 1000

# ---- Verilator Sources ------------------------------------------------------
VERILATOR_SV := \
    shared/three_sipp_esr/rtl/three_sipp_esr_pkg.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_alu.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_regfile.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_muldiv.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_immgen.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_rvc.sv \
    rtl/mist_ep3_core.sv \
    bench/verilator/bench_top.sv

VERILATOR_CPP := verilator/main.cpp

SIM_BIN := $(V_BUILD_DIR)/Vbench_top

.PHONY: verilator verilator-mist_ep3 verilator-mist_ep3
verilator: $(SIM_BIN)
verilator-mist_ep3: $(SIM_BIN)
verilator-mist_ep3: $(SIM_BIN)

$(SIM_BIN): $(VERILATOR_SV:%=$(ROOT_DIR)/%) $(BENCH_DIR)/$(VERILATOR_CPP) | $(SIM_DIR)
	@echo "[VERILATOR] Building MIST-EP3 simulation model..."
	mkdir -p $(V_BUILD_DIR)
	$(VERILATOR) --Mdir "$(V_BUILD_DIR)" -o Vbench_top \
	    --cc --exe --build -O2 --public-flat-rw -CFLAGS "-O2 -std=c++17" \
	    --top-module bench_top \
	    -I$(ROOT_DIR)/shared/three_sipp_esr/rtl \
	    -I$(ROOT_DIR)/rtl \
	    -Wno-lint -Wno-UNOPTFLAT -Wno-fatal \
	    $(BENCH_DIR)/verilator/mist_ep3.vlt \
	    $(VERILATOR_SV:%=$(ROOT_DIR)/%) \
	    $(realpath $(BENCH_DIR)/$(VERILATOR_CPP))
	@echo "[VERILATOR] MIST-EP3 build complete: $@"

$(SIM_DIR):
	mkdir -p $@

# ---- CoreMark Target --------------------------------------------------------
COREMARK_HEX := $(BUILD_DIR)/coremark.hex
COREMARK_ELF := $(BUILD_DIR)/coremark.elf

COREMARK_SRCS_UPSTREAM := \
    $(COREMARK_SRC)/core_list_join.c \
    $(COREMARK_SRC)/core_main.c \
    $(COREMARK_SRC)/core_matrix.c \
    $(COREMARK_SRC)/core_state.c \
    $(COREMARK_SRC)/core_util.c

COREMARK_PORT := \
    $(BENCH_DIR)/coremark/port/core_portme.c

COREMARK_ALL_SRCS := \
    $(COMMON_SRCS) \
    $(COREMARK_SRCS_UPSTREAM) \
    $(COREMARK_PORT)

COREMARK_CFLAGS := $(COMMON_CFLAGS) \
    $(COMMON_INC) \
    -I$(COREMARK_SRC) \
    -I$(BENCH_DIR)/coremark/port \
    -DITERATIONS=$(ITERATIONS) \
    -DMEM_METHOD=MEM_STATIC \
    -DMULTITHREAD=1 \
    -DUSE_FORK=0 \
    -DUSE_PTHREAD=0 \
    -DHAS_FLOAT=0 \
    -DHAS_TIME_H=0 \
    -DUSE_CLOCK=0 \
    -DHAS_STDIO=0 \
    -DHAS_PRINTF=1 \
    -DCOMPILER_FLAGS='"$(ARCH_FLAGS) -O2"' \
    -DCOMPILER_VERSION='"$(shell $(RISCV_GCC) --version | head -1)"' \
    -DPERFORMANCE_RUN=1

.PHONY: coremark
coremark: $(COREMARK_HEX)

$(COREMARK_HEX): $(COREMARK_ELF) | $(BUILD_DIR)
	$(OBJCOPY) -O binary $< $(BUILD_DIR)/coremark.bin
	python3 $(ROOT_DIR)/shared/sw/bin2hex.py $(BUILD_DIR)/coremark.bin $@
	$(SIZE) $<
	@echo "[COREMARK] Hex: $@"

$(COREMARK_ELF): $(COREMARK_ALL_SRCS) $(CRT0) | $(BUILD_DIR)
	@echo "[COREMARK] Compiling (ITERATIONS=$(ITERATIONS))..."
	$(RISCV_GCC) $(COREMARK_CFLAGS) $(LDFLAGS) \
	    -Wl,-Map=$(BUILD_DIR)/coremark.map \
	    -o $@ $(filter %.c %.S,$^) -lgcc

$(BUILD_DIR):
	mkdir -p $@

# ---- Dhrystone Target -------------------------------------------------------
DHRYSTONE_HEX := $(ROOT_DIR)/dhrystone/build/dhrystone.hex
DHRYSTONE_ELF := $(ROOT_DIR)/dhrystone/build/dhrystone.elf

DHRYSTONE_SRCS := \
    $(COMMON_SRCS) \
    $(ROOT_DIR)/dhrystone/dhrystone_support.c \
    $(ROOT_DIR)/dhrystone/dhry_1.c \
    $(ROOT_DIR)/dhrystone/dhry_2.c

DHRYSTONE_CFLAGS := $(COMMON_CFLAGS) \
    $(COMMON_INC) \
    -I$(ROOT_DIR)/dhrystone \
    -std=gnu99 \
    -DNUM_RUNS=$(NUM_RUNS) \
    -DTIME -DRISCV \
    -Wno-implicit-int -Wno-return-type -Wno-implicit-function-declaration

.PHONY: dhrystone
dhrystone: $(DHRYSTONE_HEX)

$(DHRYSTONE_HEX): $(DHRYSTONE_ELF)
	$(OBJCOPY) -O binary $< $(ROOT_DIR)/dhrystone/build/dhrystone.bin
	python3 $(ROOT_DIR)/shared/sw/bin2hex.py $(ROOT_DIR)/dhrystone/build/dhrystone.bin $@
	$(SIZE) $<

$(DHRYSTONE_ELF): $(DHRYSTONE_SRCS) $(CRT0)
	@mkdir -p $(ROOT_DIR)/dhrystone/build
	@echo "[DHRYSTONE] Compiling..."
	$(RISCV_GCC) $(DHRYSTONE_CFLAGS) $(LDFLAGS) \
	    -Wl,-Map=$(ROOT_DIR)/dhrystone/build/dhrystone.map \
	    -o $@ $(filter %.c %.S,$^) -lgcc

# ---- Run Targets ------------------------------------------------------------
TIMEOUT_CYCLES ?= 2000000000

.PHONY: run-coremark run-mist_ep3-coremark run-mist_ep3-coremark
run-coremark: run-mist_ep3-coremark
run-mist_ep3-coremark: run-mist_ep3-coremark
run-mist_ep3-coremark: $(SIM_BIN) $(COREMARK_HEX) | $(MIST_EP3_RESULTS) $(RESULTS_DIR)
	@echo "[RUN/MIST-EP3] CoreMark..."
	set -o pipefail; $(SIM_BIN) --hex $(COREMARK_HEX) --name coremark \
	    --max-cycles $(TIMEOUT_CYCLES) \
	    | tee $(MIST_EP3_RESULTS)/coremark.log

.PHONY: run-dhrystone run-mist_ep3-dhrystone run-mist_ep3-dhrystone
run-dhrystone: run-mist_ep3-dhrystone
run-mist_ep3-dhrystone: run-mist_ep3-dhrystone
run-mist_ep3-dhrystone: $(SIM_BIN) $(DHRYSTONE_HEX) | $(MIST_EP3_RESULTS) $(RESULTS_DIR)
	@echo "[RUN/MIST-EP3] Dhrystone..."
	set -o pipefail; $(SIM_BIN) --hex $(DHRYSTONE_HEX) --name dhrystone \
	    --max-cycles $(TIMEOUT_CYCLES) \
	    | tee $(MIST_EP3_RESULTS)/dhrystone.log

.PHONY: run-mist_ep3 run-mist_ep3 run-all
run-mist_ep3: run-mist_ep3-coremark run-mist_ep3-dhrystone
run-mist_ep3: run-mist_ep3
run-all: run-mist_ep3

$(RESULTS_DIR):
	mkdir -p $@

$(MIST_EP3_RESULTS):
	mkdir -p $@

.PHONY: report
report: run-mist_ep3 | $(RESULTS_DIR)
	python3 $(BENCH_DIR)/run_bench.py \
	    --results-dir $(MIST_EP3_RESULTS) \
	    --iterations $(ITERATIONS)

.PHONY: all
all: $(SIM_BIN) coremark dhrystone run-mist_ep3 report

.PHONY: clean
clean:
	rm -rf $(BUILD_DIR) $(ROOT_DIR)/dhrystone/build $(RESULTS_DIR)
	echo "Cleaned benchmark artifacts."
