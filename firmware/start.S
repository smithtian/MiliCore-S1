.section .init,"ax"
.global _start
_start:
  lui sp,8
  la t0,__bss_start
  la t1,__bss_end
2: bgeu t0,t1,3f
  sw zero,0(t0)
  addi t0,t0,4
  j 2b
3:
  csrr a0,mhartid
  call main
1: j 1b
