.section .init,"ax"
.global _start
_start:
  lui sp,8
  csrr a0,mhartid
  call main
1: j 1b
