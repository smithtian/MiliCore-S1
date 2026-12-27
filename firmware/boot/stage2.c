// MC08 application, resident in each private BRAM. Only hart 0 touches
// Flash / UART. Nothing in the DDR image runs before its full CRC passes.
#include "io.h"
#include "ddr.h"
#include "transport.h"

#define DDR_LOADER
#define BUF ((volatile u32 *)DDR_BASE)
static u32 SIZE,CRC;
static int valid(u32 n) { return n>=4 && n<=0xfff00u && !(n&3); }
#include "flash.h"

static void jump_ddr(void) {
    BARRIER();
    __asm__ volatile(".word 0x0000100f\nli t0,0x40000000\njr t0" ::: "t0","memory");
    __builtin_unreachable();
}

static int load(void) {
    Header h;
    u32 a=identify()?latest(&h):0;
    if(!a) return 0;
    if(read_flash(a+256,BUF,h.n)!=h.crc || crc32(BUF,h.n)!=h.crc) return 0;
    say(a==SLOT?"MC12 A":"MC12 B");
    return 1;
}

static int download(int save) {
    u32 h[3];
    say("MC12 HEADER");
    if(!receive(h,sizeof h) || h[0]!=0x3231434du || !valid(h[1])) {
        say("MC12 ERR HEADER"); return 0;
    }
    SIZE=h[1]; CRC=h[2];
    say("MC12 DATA");
    if(!receive(BUF,SIZE)) { say("MC12 ERR RX"); return 0; }
    if(crc32(BUF,SIZE)!=CRC) { say("MC12 ERR CRC"); return 0; }
    if(save) {
        if(!persist()) { say("MC12 ERR FLASH"); return 0; }
        say("MC12 SAVED");
    }
    return 1;
}

int main(unsigned hart) {
    if(hart) {
        u32 bit=1u<<hart;
        while(!(POST&bit)) {}
        ACK=bit;
        jump_ddr();
    }
    int automatic=1;
    for(;;) {
        say("MC12 READY");
        u32 start=read_cycle();
        int ch;
        do {
            ch=getch_nowait();
            if(ch=='!') {
                IO_WDT_SET(CLOCK_HZ/100);
                for(;;) {}
            }
            if(ch=='P' || ch=='U' || ch=='G') break;
        } while(read_cycle()-start<CLOCK_HZ);
        if(DDR_STATUS!=1) { say("MC12 ERR DDR"); continue; }
        if(ch=='U' || ch=='P') {
            automatic=0;
            if(!download(ch=='P')) continue;
        } else if(automatic || ch=='G') {
            automatic=0;
            if(!load()) { say("MC12 NO IMAGE"); continue; }
        } else continue;
        say("MC12 OK");
        while(STATUS&16) {}
        send(14);
        while(POST&14) {}
        jump_ddr();
    }
}
