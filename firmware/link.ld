ENTRY(_start)
SECTIONS {
 . = 0;
 .text : { KEEP(*(.init)) *(.text*) }
 .rodata : { *(.rodata*) }
 .data : { *(.data*) *(.sdata*) }
 .bss : { *(.bss*) *(.sbss*) }
 ASSERT(. < 0x7000, "reserve 4K stack")
}
