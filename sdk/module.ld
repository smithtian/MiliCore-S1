ENTRY(_start)
SECTIONS {
  . = 0x40190000;
  .text : { KEEP(*(.entry)) *(.text*) }
  .rodata : { *(.rodata*) *(.srodata*) }
  .data : { *(.data*) *(.sdata*) . = ALIGN(4); }
  .bss (NOLOAD) : { __zero = .; *(.bss*) *(.sbss*) *(COMMON) . = ALIGN(4); __limit = .; }
  ASSERT(__limit <= 0x401a0000, "module code + data + BSS exceeds 64 KiB")
}
