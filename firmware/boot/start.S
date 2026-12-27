.section .init,"ax"
.global _start
_start:
  li sp,0xff0
  csrr a0,mhartid
  call boot
1: j 1b
