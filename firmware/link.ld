ENTRY(_start)
SECTIONS {
 . = 0;
 .text : { KEEP(*(.init)) *(.text*) }
 .rodata : { *(.rodata*) }
 .data : { *(.data*) *(.sdata*) }
 .bss : { . = ALIGN(4); __bss_start = .; *(.bss*) *(.sbss*) . = ALIGN(4); __bss_end = .; }
 ASSERT(. < 0x7000, "reserve 4K stack")
}
