#include "milicore.h"
#define MSG REG(0x10000000)
#define REPLY REG(0x10000004)
#define BENCH_BUSY REG(0x10000008)
static void fail(u32 n) {
    SET=4;
    if(!hart_id()) printf("FAIL round=%u\r\n",n);
    for (;;) {}
}
static void wait_for_ipi(u32 n) {
    u32 start=MTIME;
    while(!incoming) if(MTIME-start>50000000u) {
        if(!BENCH_BUSY) fail(n);
        start=MTIME;
    }
    incoming=0;
    BARRIER();
}
int main(unsigned hart) {
    irq_init();
    alarm_at(ticks()+512);
    while(!alarms) {}
    u32 mask=1u<<hart;
    if(!hart) {
        BENCH_BUSY=0;
        printf("MiliCore-S1 v0.3 50MHz\r\n");
    }
    u32 start=MTIME;
    for(u32 n=1;;++n) {
        if(!hart) {
            MSG=n;
            send(2);
            wait_for_ipi(n);
            if(REPLY!=(n^0x5a5aa5a5u)) fail(n);
            if(n==1024) printf("IPC %u PASS ticks=%u\r\n",n,MTIME-start);
            if(n==1000000) { SET=8; printf("IPC %u PASS\r\n",n); }
            if(!(n&255)) {
                int c=getch_nowait();
                if(c=='?') printf("round=%u timer=%u\r\n",n,alarms);
                if(c=='b' || c=='v') {
                    BENCH_BUSY=1;
                    benchmark(c=='v');
                    BENCH_BUSY=0;
                }
            }
        } else {
            wait_for_ipi(n);
            REPLY=MSG^0x5a5aa5a5u;
            send(1);
        }
        if(n & (4096u<<hart)) SET=mask;
        else CLR=mask;
    }
}
