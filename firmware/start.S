.section .init,"ax"
.global _start
_start:
  lui sp,8
#ifdef SINGLE_HART
  // Only the primary initializes shared .data/.bss and calls main.
  csrr t0,mhartid
  bnez t0,1f
#endif
#ifdef RESTORE_DATA
  la t0,__data_load
  la t1,__data_start
  la t2,__data_end
4: bgeu t1,t2,5f
  lw a0,0(t0)
  sw a0,0(t1)
  addi t0,t0,4
  addi t1,t1,4
  j 4b
5:
#endif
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
