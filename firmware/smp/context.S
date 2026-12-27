// Loader has already acknowledged RUN on harts 1..3. Only hart 0
// copies .data and clears .bss; secondaries wait on a fresh mailbox bit.
.section .init,"ax"
.global _start
_start:
    lui sp,8
    csrr a0,mhartid
    beqz a0,0f
    tail secondary
0:
    la t0,__data_load
    la t1,__data_start
    la t2,__data_end
1:  bgeu t1,t2,2f
    lw a0,0(t0)
    sw a0,0(t1)
    addi t0,t0,4
    addi t1,t1,4
    j 1b
2:  la t1,__bss_start
    la t2,__bss_end
3:  bltu t1,t2,4f
    tail main
4:
    sw zero,0(t1)
    addi t1,t1,4
    j 3b

.text
// 128 bytes: mepc, ra, mstatus, x3..x31. sp is implicit.
// No private pointer may survive a switch. C interrupt code uses private BRAM.
.macro current reg,tmp
    csrr \tmp,mhartid
    slli \tmp,\tmp,2
    la \reg,pxCurrentTCBs
    add \reg,\reg,\tmp
    lw \reg,0(\reg)
.endm
.balign 4
.global trapEntry
trapEntry:
    addi sp,sp,-128
    sw ra,4(sp)
    .irp n,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    sw x\n,4*\n(sp)
    .endr
    csrr t0,mepc
    sw t0,0(sp)
    csrr t0,mstatus
    sw t0,8(sp)
    current t0,t1
    sw sp,0(t0)
    mv a0,sp
    lui sp,8
    call dispatch
.global restoreTask
restoreTask:
    current t0,t1
    lw sp,0(t0)
    lw t0,0(sp)
    csrw mepc,t0
    lw t0,8(sp)
    csrw mstatus,t0
    lw ra,4(sp)
    .irp n,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    lw x\n,4*\n(sp)
    .endr
    addi sp,sp,128
    mret
