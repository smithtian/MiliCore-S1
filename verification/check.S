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
  csrw minstret,zero
  csrr t0,minstret
  bnez t0,fail
  csrr t0,instret
  li t1,2
  bne t0,t1,fail
  li t0,-2
  csrw minstret,t0
  nop
  nop
  csrr t0,minstreth
  li t1,1
  bne t0,t1,fail
  # Fire a timer while DIV is in flight and verify precise restart.
  la t0,interrupted
  csrw mtvec,t0
  li s3,0x20003000
  csrr t0,mhartid
  slli t0,t0,3
  add s4,s3,t0
  li s5,0
  li t2,128
  csrw mie,t2
  csrsi mstatus,8
  li a0,-100
  li a1,7
  sw zero,12(s4)
  lw t0,0(s3)
  addi t0,t0,22
  sw t0,8(s4)
restart:
  div a2,a0,a1
  addi a2,a2,14
  bnez a2,fail
  li t0,1
  bne s5,t0,fail
  csrr t0,cycle
  rem a2,a0,a1
  csrr t1,mcycle
  sub t1,t1,t0
  sltiu t1,t1,32
  bnez t1,fail
  addi a2,a2,2
  bnez a2,fail
  csrr t0,mhartid
  li t1,1
  sll t1,t1,t0
  sw t1,0(s0)
1: j 1b
interrupted:
  csrr t0,mcause
  li t1,0x80000007
  bne t0,t1,fail
  csrr t0,mepc
  la t1,restart
  bne t0,t1,fail
  li t0,-1
  sw t0,12(s4)
  addi s5,s5,1
  mret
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
