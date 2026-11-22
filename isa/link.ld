/* isa/link.ld — link script for the official riscv-tests on the MIST-EP3 SoC.

   Everything (code, rodata, data) is laid out contiguously from 0x8000_0000,
   the base of the SoC's shared DRAM.  tb_mist_ep3_isa.sv loads the resulting image
   into BOTH the fetch IMEM and the DRAM at the same word offsets, so a fetch
   and a load of the same address see the same initial bytes; stores land in
   DRAM only (the SoC's IMEM port is read-only — see rtl/mist_ep3_soc.sv).

   The image must fit in 32 KB, the size of both memories in that SoC
   configuration; run_isa.sh checks the built image size. */
OUTPUT_ARCH(riscv)
ENTRY(_start)

SECTIONS {
  . = 0x80000000;
  .text.init : { KEEP(*(.text.init)) }
  .text      : { *(.text) *(.text.*) }
  .rodata    : { *(.rodata) *(.rodata.*) *(.srodata*) }
  . = ALIGN(8);
  .data      : { *(.data) *(.data.*) *(.sdata*) }
  . = ALIGN(8);
  .bss       : { *(.bss) *(.bss.*) *(.sbss*) *(COMMON) }
  . = ALIGN(4);
  _end = .;
}
