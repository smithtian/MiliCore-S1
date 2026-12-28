// Maximum MC08 image linked at 0x1000. The final instruction is at 0x6ffc.
.section .text,"ax"
.global _start
_start:
    lui sp,8
    csrr s0,mhartid
    addi s1,s0,42
    li t0,0x7000
    sw s1,0(t0)
    sw s0,-4(sp)
    li t0,0x4000
    sw s1,0(t0)
    sw s0,-4(t0)
    // Same cache index and low address bits as the private function.
    li s2,0x40003000
    li t0,0x00700513
    sw t0,0(s2)
    li t0,0x00008067
    sw t0,4(s2)
    .word 0x0000100f
    jal ra,boundary
    li s3,11
    bne a0,s3,fail
    jalr ra,0(s2)
    li t0,7
    bne a0,t0,fail
    jal ra,private
    bne a0,s3,fail
    jal ra,last
    li t0,0x7000
    lw t1,0(t0)
    bne t1,s1,fail
    lw t1,-4(sp)
    bne t1,s0,fail
    li t0,0x4000
    lw t1,0(t0)
    bne t1,s1,fail
    lw t1,-4(t0)
    bne t1,s0,fail
    li t0,0x20000000
    li t1,1
    sll t1,t1,s0
    sw t1,0(t0)
1:  j 1b
fail:
    ebreak
.org 0x1ffc
boundary:
    nop
private:
    li a0,11
    ret
.org 0x5ffc
last:
    ret
