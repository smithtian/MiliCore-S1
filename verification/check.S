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
  # Atomic alignment, PMA and encoding traps must have no side effects.
  li a4,0x10000002
  li s2,4
  lr.w t0,(a4)
  li s2,6
  amoadd.w t0,t1,(a4)
  li s2,5
  lr.w t0,(zero)
  li s2,7
  amoswap.w t0,t1,(s0)
  li s2,2
  .word 0x1010202f  # LR with nonzero rs2
  li t0,13
  bne t0,s1,fail
  # Each hart checks all word AMOs at a different address.
  li a4,0x10000100
  csrr a5,mhartid
  slli a6,a5,4
  add a4,a4,a6
  sw zero,0(a4)
  .macro check_amo instr,old,arg,new
    li t1,\arg
    \instr t2,t1,(a4)
    li t3,\old
    bne t2,t3,fail
    lw t2,0(a4)
    li t3,\new
    bne t2,t3,fail
  .endm
  check_amo amoswap.w.aqrl,0,-1,-1
  check_amo amoadd.w,-1,3,2
  check_amo amoxor.w,2,7,5
  check_amo amoor.w,5,8,13
  check_amo amoand.w,13,7,5
  check_amo amomin.w,5,-7,-7
  check_amo amomax.w,-7,3,3
  check_amo amomaxu.w,3,-8,-8
  check_amo amominu.w,-8,2,2
  lr.w t0,(a4)
  li t1,2
  bne t0,t1,fail
  sc.w t0,zero,(a4)
  bnez t0,fail
  sc.w t0,t1,(a4)
  beqz t0,fail
  # Concurrent pairs 0/1 and 2/3 test cross-hart reservation loss.
  li a4,0x10000200
  li a6,0x20002000
  andi t3,a5,2
  slli t3,t3,2
  add a4,a4,t3
  li a7,1
  sll a7,a7,a5
  andi t3,a5,1
  bnez t3,writer
  sw zero,0(a4)
  lr.w t0,(a4)
  slli t0,a7,1
  sw t0,0(a6)
wait_reply:
  lw t0,0(a6)
  and t0,t0,a7
  beqz t0,wait_reply
  sw t0,4(a6)
  sc.w t0,zero,(a4)
  beqz t0,fail
  lw t0,0(a4)
  li t1,0x5500
  bne t0,t1,fail
  j synchronized
writer:
  lw t0,0(a6)
  and t0,t0,a7
  beqz t0,writer
  sw t0,4(a6)
  li t0,0x55
  sb t0,1(a4)
  srli t0,a7,1
  sw t0,0(a6)
synchronized:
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
  addi t0,t0,29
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
  li t0,16
  sw t0,0(s0)
  j fail
