#include "io.h"
#define MSG REG(0x10000000)
#define COMMAND REG(0x10000004)
#define LOCK REG(0x10000010)
#define PROTECTED REG(0x10000014)
#define LRCOUNT REG(0x10000018)
#define AMOCOUNT REG(0x1000001c)
#define ARRIVED REG(0x10000020)
#define EPOCH REG(0x10000024)
#define TOKEN(h) REG(0x10000040+((h)<<2))

static void fail(u32 n) {
    SET=4;
    if(!hart_id()) printf("FAIL round=%u\r\n",n);
    for (;;) {}
}
static void wait_for_ipi(u32 n) {
    u32 start=read_cycle();
    while(!incoming) if(read_cycle()-start>CLOCK_HZ) {
        if(!COMMAND) fail(n);
        start=read_cycle();
    }
    incoming=0;
    BARRIER();
}
// One arrival per hart per generation. The last arrival clears the count
// before publishing the new generation. No hart can lap a slower peer.
void rendezvous(void) {
    u32 epoch=EPOCH;
    if(__atomic_fetch_add(&ARRIVED,1,__ATOMIC_ACQ_REL)==HARTS-1) {
        ARRIVED=0;
        BARRIER();
        EPOCH=epoch+1;
    } else {
        u32 start=read_cycle();
        while(EPOCH==epoch) if(read_cycle()-start>CLOCK_HZ) fail(epoch);
    }
    BARRIER();
}
static void self_test(u32 hart) {
    if(!hart) {
        COMMAND=ARRIVED=EPOCH=LOCK=PROTECTED=LRCOUNT=AMOCOUNT=0;
        printf("MiliCore-S1 v0.6 4x75MHz\r\n");
        send(14);
    } else wait_for_ipi(0);
    rendezvous();
    int rc=io_check(hart);
    if(rc) fail(100+rc);
    rendezvous();
    if(!hart) printf("IO PASS IRQ=4 WDT=%u\r\n",IO_WDT_CAUSE);
    for(u32 d=1;d<HARTS;++d) {
        u32 dst=(hart+d)&3;
        TOKEN(dst)=(d<<8)|hart;
        send(1u<<dst);
        wait_for_ipi(0);
        if(TOKEN(hart)!=((d<<8)|((hart-d)&3))) fail(d);
        rendezvous();
    }
    for(u32 i=0;i<512;i++) {
        spin_lock(&LOCK);
        ++PROTECTED;
        spin_unlock(&LOCK);
        lrsc_inc(&LRCOUNT);
        __atomic_fetch_add(&AMOCOUNT,1,__ATOMIC_SEQ_CST);
    }
    rendezvous();
    if(!hart) {
        if(LOCK || PROTECTED!=2048 || LRCOUNT!=2048 || AMOCOUNT!=2048) fail(0);
        printf("IPI=12 LOCK=%u LRSC=%u AMO=%u PASS\r\n",PROTECTED,LRCOUNT,AMOCOUNT);
    }
}
static void command(int c) {
    if(c=='w') {
        IO_WDT_SET(CLOCK_HZ/100);
        for (;;) {}
    }
    if(c=='b'||c=='v'||c=='p'||c=='t') {
        COMMAND=c;
        if(c=='p'||c=='t') send(14);
        benchmark(c=='v'||c=='t',c=='p'||c=='t');
        COMMAND=0;
    }
}
int main(unsigned hart) {
    irq_init();
    alarm_at(ticks()+512);
    while(!alarms) {}
    self_test(hart);
    u32 start=MTIME;
    for(u32 n=1;;++n) {
        if(!hart) {
            MSG=n;
            send(2);
            wait_for_ipi(n);
            if(MSG!=(n^0x01010101u^0x02020202u^0x04040404u)) fail(n);
            if(n==1024) printf("IPC %u PASS ticks=%u\r\n",n,MTIME-start);
            if(n==1000000) { SET=8; printf("IPC %u PASS\r\n",n); }
            if(!(n&255)) {
                int c=getch_nowait();
                if(c=='?') printf("round=%u timer=%u\r\n",n,alarms);
                else command(c);
            }
        } else {
            wait_for_ipi(n);
            u32 cmd=COMMAND;
            if(cmd=='p'||cmd=='t') {
                benchmark(cmd=='t',1);
                wait_for_ipi(n);
            }
            u32 x=MSG;
            if(x!=(n^((hart==1)?0u:(hart==2)?0x01010101u:0x03030303u))) fail(n);
            MSG=x^(0x01010101u<<(hart-1));
            send(1u<<((hart+1)&3));
        }
        if(hart<2) {
            if(n & (4096u<<hart)) SET=1u<<hart;
            else CLR=1u<<hart;
        }
    }
}
