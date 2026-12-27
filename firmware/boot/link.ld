ENTRY(_start)
SECTIONS {
 . = 0;
 .text : { KEEP(*(.init)) *(.text*) }
 .rodata : { *(.rodata*) *(.srodata*) }
 .data : { *(.data*) *(.sdata*) *(.bss*) *(.sbss*) }
 ASSERT(SIZEOF(.data) == 0, "boot requires stateless code")
 ASSERT(. <= 0xe00, "boot stack overlaps loader")
}
