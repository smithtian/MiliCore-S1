// RAM-only v1.2+ benchmark. Four harts start each phase together; the
// slowest hart determines the reported cycles for the whole phase.
#include "ddr.h"
#include "io.h"
#define PHASE(h) REG(0x10000100u+4*(h))
#define RESULT(h,n) REG(0x10000200u+32*(h)+4*(n))
#define WORDS 16384u
#define CALLS 32u
#define CODE (DDR_BASE+0x20000u)
typedef u32 (*Function)(u32);

static void sync_phase(u32 h,u32 phase) {
    BARRIER();
    PHASE(h)=phase;
    for(u32 k=0;k<HARTS;k++) while(PHASE(k)<phase) {}
    BARRIER();
}
static u32 slowest(u32 n) {
    u32 worst=0;
    for(u32 k=0;k<HARTS;k++) {
        u32 cycles=RESULT(k,n);
        if(cycles>worst) worst=cycles;
    }
    return worst;
}
int main(unsigned h) {
    if(h==0) {
        IO_WDT_SET(5*CLOCK_HZ);
        if(DDR_STATUS!=1) {printf("FAIL DDR offline\r\n"); for(;;) {}}
        for(u32 i=0;i<4;i++) PHASE(i)=0;
        // 511 ADDI a0,a0,1 and one RET, exactly 64 cache lines.
        volatile u32 *code=(volatile u32 *)CODE;
        for(u32 i=0;i<511;i++) code[i]=0x00150513;
        code[511]=0x00008067;
        send(14);
    } else {
        while(!(POST&(1u<<h))) {}
        ACK=1u<<h;
    }
    u32 errors=0;
    for(u32 mode=0;mode<2;mode++) {
        sync_phase(h,mode+1);
        u32 sum=h;
        u32 start=read_cycle();
        for(u32 i=0;i<CALLS;i++) {
            if(!mode) __asm__ volatile(".word 0x0000100f" ::: "memory");
            sum=((Function)CODE)(sum);
        }
        RESULT(h,mode)=read_cycle()-start;
        if(sum!=h+CALLS*511) errors++;
    }
    volatile u32 *p=(volatile u32 *)(DDR_BASE+0x40000u+h*0x10000u);
    sync_phase(h,3);
    u32 start=read_cycle();
    for(u32 i=0;i<WORDS;i++) p[i]=(i^h);
    RESULT(h,2)=read_cycle()-start;
    sync_phase(h,4);
    start=read_cycle();
    for(u32 i=0;i<WORDS;i++) if(p[i]!=(i^h)) errors++;
    RESULT(h,3)=read_cycle()-start;
    RESULT(h,4)=errors;
    sync_phase(h,5);
    if(!h) {
        printf("%s BENCH cold=%u warm=%u write=%u read=%u\r\n",
          slowest(4)?"FAIL":"PASS",slowest(0),slowest(1),slowest(2),slowest(3));
        while(STATUS&16) {}
        IO_WDT_SET(CLOCK_HZ/100);
    }
    for(;;) {}
}
