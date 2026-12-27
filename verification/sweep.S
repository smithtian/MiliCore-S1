// Unrolled on purpose: every hart must retire 64 KiB of real RV32I
// instructions, evicting every cache line repeatedly, before SMP starts.
.section .sweep,"ax"
.balign 4
.global sweep
sweep:
    mv t0,a0
    .rept 8192
    addi a0,a0,1
    xori a0,a0,1024
    .endr
    // The low ten bits wrap eight times. The alternating XOR cancels.
    li t1,8192
    add t0,t0,t1
    bne t0,a0,1f
    auipc a0,0
    ret
1:  li a0,0
    ret
