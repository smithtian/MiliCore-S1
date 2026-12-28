ENTRY(_start)
SECTIONS {
 . = 0x1000;
 .text : { KEEP(*(.init)) *(.text*) }
 .rodata : { *(.rodata*) *(.srodata*) . = ALIGN(16); }
 /* Preserve data initializers in BRAM across KEY1 and watchdog resets. */
 __data_load = .;
 .data (__data_load + 256) : AT(__data_load) {
   __data_start = .; *(.data*) *(.sdata*) . = ALIGN(4); __data_end = .;
 }
 ASSERT(SIZEOF(.data) <= 256, "increase data shadow")
 .bss (NOLOAD) : { . = ALIGN(4); __bss_start = .; *(.bss*) *(.sbss*) . = ALIGN(4); __bss_end = .; }
 ASSERT(. < 0x7000, "reserve 4K boot stack")
 .ddr 0x40000000 (NOLOAD) : AT(0x40000000) {
   __ddr_start = .; KEEP(*(.ddr .ddr.*)) . = ALIGN(16); __ddr_end = .;
 }
 ASSERT(SIZEOF(.ddr)<=0x0fff0000, "DDR3 overflow")
}
