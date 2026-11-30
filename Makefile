# Makefile -- top-level entry point for MIST-EP3 workflows

.PHONY: all sim test clean help

all: sim

sim:
	./build.sh

test:
	./run_tests.sh

clean:
	rm -rf sim/ build/ programs/build/ obj_dir/

help:
	@echo "MIST-EP3 Build & Test Targets:"
	@echo "  make              compile RTL & run SMP dual-hart smoke via Verilator"
	@echo "  make sim          run 2-hart SMP smoke test"
	@echo "  make test         run full regression check (expected.txt)"
	@echo "  make clean        clean simulation artifacts"
