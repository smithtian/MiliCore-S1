ENTRY(_start)
SECTIONS {
 /DISCARD/ : { *(.eh_frame*) }
 . = 0x40000000;
 .text : { KEEP(*(.init)) *(.text*) *(.sweep) }
 .rodata : { *(.rodata*) *(.srodata*) . = ALIGN(16); }
 __data_load = .;
 .data 0x10000000 : AT(__data_load) {
   __data_start = .; *(.data*) *(.sdata*) . = ALIGN(4); __data_end = .;
 }
 ASSERT(__data_load + SIZEOF(.data) <= 0x400fff00, "MC12 image too large")
 .bss (NOLOAD) : { __bss_start = .; *(.bss*) *(.sbss*) . = ALIGN(4); __bss_end = .; }
 ASSERT(__bss_end <= 0x10007000, "shared BRAM overflow")
 .ddr 0x40100000 (NOLOAD) : AT(0x40100000) {
   KEEP(*(.ddr .ddr.*)) . = ALIGN(16);
 }
 ASSERT(!DEFINED(mc_shell_reserve) || . <= 0x40190000, "shell DDR data overlaps module arena")
 ASSERT(SIZEOF(.ddr)<=0x0fb00000, "DDR3 overflow")
}
