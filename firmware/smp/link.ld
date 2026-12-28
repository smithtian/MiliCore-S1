ENTRY(_start)
SECTIONS {
 . = 0x1000;
 .text : { KEEP(*(.init)) *(.text*) }
 .rodata : { *(.rodata*) *(.srodata*) . = ALIGN(16); }
 __data_load = .;
 .data 0x10000000 : AT(__data_load) {
   __data_start = .; *(.data*) *(.sdata*) . = ALIGN(4); __data_end = .;
 }
 ASSERT(__data_load + SIZEOF(.data) <= 0x7000, "MC08 image too large")
 .bss (NOLOAD) : { __bss_start = .; *(.bss*) *(.sbss*) . = ALIGN(4); __bss_end = .; }
 ASSERT(__bss_end <= 0x10007000, "shared BRAM overflow")
 .ddr 0x40000000 (NOLOAD) : AT(0x40000000) {
   KEEP(*(.ddr .ddr.*)) . = ALIGN(16);
 }
 ASSERT(SIZEOF(.ddr)<=0x0fff0000, "DDR3 overflow")
}
