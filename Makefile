# Makefile -- top-level entry point for MIST-EP3 workflows

.PHONY: all sim test clean help

all: sim

sim:
	./build.sh sim

test:
	./run_tests.sh

clean:
	./build.sh clean
	rm -rf sim/

help:
	@echo "MIST-EP3 Build & Test Targets:"
	@echo "  make              compile RTL & run directed programs via Verilator"
	@echo "  make sim          run directed programs on 2 and 4 harts"
	@echo "  make test         run full regression check (expected.txt)"
	@echo "  make clean        clean simulation artifacts"
