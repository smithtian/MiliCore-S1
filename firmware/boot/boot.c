#include "milicore.h"

// The first 4 KiB of each private RAM contain code, boot stack and metadata.
#define APP ((volatile u32 *)0x1000u)
#define LENGTH REG(0xff8u)
#define CHECK REG(0xffcu)
#define BUF ((volatile u32 *)0x10000000u)
#define CMD REG(0x10007000u)
#define SIZE REG(0x10007004u)
#define CRC REG(0x10007008u)
#define RESULT(h) REG(0x10007010u+4*(h))
enum { VERIFY=1, INSTALL, RUN };

static void say(const char *s) {
    while(*s) putch(*s++);
    putch('\r'); putch('\n');
}
static u32 step(u32 c,u32 v) {
    c^=v;
    for(int k=0;k<32;k++) c=(c>>1)^(0xedb88320u & (0u-(c&1)));
    return c;
}
static u32 crc32(volatile u32 *p,u32 bytes) {
    u32 c=~0u;
    for(u32 i=0;i<bytes/4;i++) {
        c=step(c,p[i]);
    }
    return ~c;
}
static int valid(u32 n) { return n>=4 && n<=0x6000 && !(n&3); }
#include "flash.h"
static int local(u32 mode) {
    u32 n=SIZE,crc=CRC;
    if(!valid(n)) return 0;
    if(mode==INSTALL) {
        LENGTH=0;
        for(u32 i=0;i<n/4;i++) APP[i]=BUF[i];
        CHECK=crc;
        LENGTH=n;
    }
    return n==LENGTH && crc==CHECK && APP[0]==0x8137 && crc32(APP,n)==crc;
}
static void launch(void) {
    BARRIER();
    __asm__ volatile("li t0,0x1000\n jr t0" ::: "t0","memory");
    __builtin_unreachable();
}
static void worker(u32 h) {
    u32 bit=1u<<h;
    for(;;) {
        while(!(POST&bit)) {}
        BARRIER();
        u32 mode=CMD;
        if(mode==RUN) {
            ACK=bit;
            launch();
        }
        RESULT(h)=local(mode);
        BARRIER();
        ACK=bit;
    }
}
static int all(u32 mode) {
    CMD=mode;
    send(14);
    int ok=local(mode);
    while(POST&14) {}
    BARRIER();
    for(u32 h=1;h<=3;h++) ok &= RESULT(h);
    return ok;
}
static int receive(volatile u32 *dest,u32 n) {
    for(u32 i=0;i<n/4;i++) {
        u32 word=0;
        for(u32 k=0;k<32;k+=8) {
            u32 start=read_cycle();
            int ch;
            do {
                ch=getch_nowait();
                if(ch==-2 || read_cycle()-start>CLOCK_HZ) return 0;
            } while(ch<0);
            word|=(u32)ch<<k;
        }
        dest[i]=word;
    }
    return 1;
}
static int download(int save) {
    u32 header[3];
    say("MC08 HEADER");
    if(!receive(header,12) || header[0]!=0x3830434d || !valid(header[1])) {
        say("MC08 ERR HEADER");
        return 0;
    }
    u32 n=header[1];
    say("MC08 DATA");
    if(!receive(BUF,n)) { say("MC08 ERR RX"); return 0; }
    if(crc32(BUF,n)!=header[2] || BUF[0]!=0x8137) {
        say("MC08 ERR CRC");
        return 0;
    }
    SIZE=n;
    CRC=header[2];
    if(save) {
        if(!persist()) { say("MC08 ERR FLASH"); return 0; }
        say("MC09 SAVED");
    }
    return all(INSTALL);
}
void boot(u32 h) {
    if(h) worker(h);
    int automatic=1;
    for(;;) {
        say("MC08 READY");
        u32 start=read_cycle();
        int ch;
        do {
            ch=getch_nowait();
            if(ch=='U' || ch=='P' || ch=='G') break;
        } while(read_cycle()-start<CLOCK_HZ*3/4);
        if(ch=='U' || ch=='P') {
            automatic=0;
            if(!download(ch=='P')) continue;
        } else if(automatic || ch=='G') {
            Header h;
            u32 slot=ch!='G' && identify()?latest(&h):0;
            if(slot) {
                read_flash(slot+256,BUF,h.n);
                SIZE=h.n;
                CRC=h.crc;
                say(slot==SLOT?"MC09 A":"MC09 B");
            } else {
                SIZE=LENGTH;
                CRC=CHECK;
            }
            if(!all(slot?INSTALL:VERIFY)) {
                say("MC08 ERR IMAGE");
                automatic=0;
                continue;
            }
        } else continue;
        say("MC08 OK");
        while(STATUS&16) {}
        CMD=RUN;
        send(14);
        while(POST&14) {}
        launch();
    }
}
