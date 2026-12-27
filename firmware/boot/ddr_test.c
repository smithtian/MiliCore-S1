// Destructive to volatile DDR contents. Run only as a temporary standalone application.
#include "ddr.h"
#include "io.h"
#define STATE(h) REG(0x10000100u+4*(h))
#define BAD(h) REG(0x10000110u+4*(h))
#define EXPECTED(h) REG(0x10000120u+4*(h))
#define ACTUAL(h) REG(0x10000130u+4*(h))
#define WORDS (DDR_BYTES/4/HARTS)
static volatile u32 *const ram=(volatile u32 *)DDR_BASE;

static void finish(void) {
    for(;;) if(getch_nowait()=='!') {
        IO_WDT_SET(CLOCK_HZ/100);
        for(;;) {}
    }
}
static void error(u32 at,u32 want,u32 got) {
    u32 h=hart_id();
    SET=4;
    EXPECTED(h)=want;
    ACTUAL(h)=got;
    BARRIER();
    BAD(h)=at;
    if(!h) {
        printf("FAIL addr=%x expected=%x got=%x\r\n",at,want,got);
        finish();
    }
    for(;;) {}
}
static void sync_phase(u32 h,u32 phase) {
    BARRIER();
    STATE(h)=phase;
    for(u32 j=0;j<HARTS;j++) {
        u64 until=ticks()+120ull*CLOCK_HZ;
        while(STATE(j)<phase) {
            if(!h && BAD(j)) error(BAD(j),EXPECTED(j),ACTUAL(j));
            if(ticks()>until) error(0x10000100+4*j,phase,STATE(j));
        }
    }
    BARRIER();
}
static void check(u32 i,u32 want) {
    u32 got=ram[i];
    if(got!=want) error(DDR_BASE+i*4,want,got);
}
static void quick(void) {
    // Hold all address-line patterns simultaneously to catch mirrored RAM.
    ram[0]=0x5aa55aa5;
    for(u32 i=1;i<DDR_BYTES/4;i<<=1) ram[i]=~i;
    ram[DDR_BYTES/4-1]=0x01234567;
    check(0,0x5aa55aa5);
    for(u32 i=1;i<DDR_BYTES/4;i<<=1) check(i,~i);
    check(DDR_BYTES/4-1,0x01234567);
    for(u32 i=0;i<4;i++) ram[i]=0x76543210u+i;
    for(u32 i=0;i<4;i++) {
        volatile unsigned char *b=(volatile unsigned char *)(ram+i);
        volatile unsigned short *s=(volatile unsigned short *)(ram+i);
        b[i]=0xab;
        u32 w=((0x76543210u+i)&~(255u<<(8*i)))|(0xabu<<(8*i));
        check(i,w);
        s[i&1]=0xcdef;
        check(i,(i&1)?(0xcdef0000u|(w&65535)):(w&0xffff0000u)|0xcdefu);
        if(s[i&1]!=0xcdef) error((u32)&s[i&1],0xcdef,s[i&1]);
    }
}
static inline u32 pattern(u32 i) { return (i*0x9e3779b1u)^0xa55a3cc3u; }
int main(unsigned h) {
    if(!h) {
        printf("DDR TEST status=%u\r\n",DDR_STATUS);
        if(DDR_STATUS!=1) error(0x20004620,1,DDR_STATUS);
        quick();
        printf("PASS address lines, first/last, byte/halfword masks\r\n");
        for(u32 i=0;i<4;i++) {STATE(i)=0; BAD(i)=0;}
        send(14);
    } else {
        while(!(POST&(1u<<h))) {}
        ACK=1u<<h;
    }
    sync_phase(h,1);
    u32 base=h*WORDS;
    for(u32 i=0;i<WORDS;i++) {
        ram[base+i]=pattern(base+i);
        if(!h && !(i&0x3fffff)) printf("write %u%%\r\n",(i>>22)*25);
    }
    sync_phase(h,2);
    if(!h) printf("PASS write 67108864 words\r\n");
    base=((h+1)&3)*WORDS;
    for(u32 i=0;i<WORDS;i++) {
        check(base+i,pattern(base+i));
        if(!h && !(i&0x3fffff)) printf("verify %u%%\r\n",(i>>22)*25);
    }
    sync_phase(h,3);
    if(!h) {
        SET=8;
        printf("PASS DDR3 256MiB harts=4 words=67108864\r\n");
        finish();
    }
    for(;;) {}
}
