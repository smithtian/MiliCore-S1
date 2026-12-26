.section .init,"ax"
.global _start
_start:
  li s0,0x20000000
  la t0,handler
  csrw mtvec,t0
  li s1,0
  addi zero,zero,7
  bnez zero,fail
  li a0,-128
  li a1,0x7000
  sw zero,0(a1)
  sb a0,1(a1)
  lb a2,1(a1)
  bne a0,a2,fail
  lbu a2,1(a1)
  addi a2,a2,-128
  bnez a2,fail
  sh a0,2(a1)
  lh a2,2(a1)
  bne a0,a2,fail
  lhu a2,2(a1)
  li t0,65408
  bne a2,t0,fail
  lw a2,0(a1)
  li t0,0xff808000
  bne a2,t0,fail
  li t1,7
  sra t0,a0,t1
  addi t0,t0,1
  bnez t0,fail
  slt t0,a0,zero
  sltu t1,zero,a0
  and t2,t0,t1
  beqz t2,fail
  j taken
  sw a0,0(s0)
taken:
  csrw mscratch,a0
  csrr t0,mscratch
  bne t0,a0,fail
  li s2,4
  lw t1,1(a1)
  li s2,6
  sh t1,1(a1)
  li s2,2
  .word 0xffffffff
  li s2,11
  ecall
  li s2,3
  ebreak
  li a3,0x30000000
  li s2,5
  lw t1,0(a3)
  li s2,7
  sw a0,0(a3)
  li s2,0
  jalr zero,2(zero)
  li t0,8
  bne t0,s1,fail
  csrr t0,mhartid
  li t1,1
  sll t1,t1,t0
  sw t1,0(s0)
1: j 1b
handler:
  csrr t0,mcause
  bne t0,s2,fail
  csrr t0,mepc
  addi t0,t0,4
  csrw mepc,t0
  addi s1,s1,1
  mret
fail:
  li t0,4
  sw t0,0(s0)
  j fail
