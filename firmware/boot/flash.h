// Micron 20 BA 18, 24-bit addresses. Two slots, header written last.
#include "nor.h"
#ifdef DDR_LOADER
#define SLOT 0xc00000u
#define SPAN 0x100000u
#define MAGIC 0x32314c4du
#else
#define SLOT 0xfe0000u
#define SPAN 65536u
#define MAGIC 0x39434c4du
#endif
typedef struct { u32 magic,seq,n,crc,check; } Header;

static int header(u32 a,Header *h) {
    read_flash(a,(u32 *)h,sizeof *h);
    return h->magic==MAGIC && valid(h->n) && h->check==crc32((u32 *)h,16);
}
// Scan without disturbing the incoming or currently installed application.
static u32 latest(Header *pick) {
    Header h;
    u32 best=0;
    for(u32 a=SLOT;a<=SLOT+SPAN;a+=SPAN) {
        if(!header(a,&h) || (best && (int)(h.seq-pick->seq)<=0)) continue;
        if(read_flash(a+256,0,h.n)!=h.crc) continue;
        best=a;
        pick->seq=h.seq; pick->n=h.n; pick->crc=h.crc;
    }
    return best;
}
static int persist(void) {
    Header h;
    if(!identify()) return 0;
    u32 prior=latest(&h);
    u32 a=prior==SLOT?SLOT+SPAN:SLOT;
    h.seq=prior?h.seq+1:1;
    h.magic=MAGIC; h.n=SIZE; h.crc=CRC;
    h.check=crc32((u32 *)&h,16);
#ifdef DDR_LOADER
    // Invalidate the target header first. Never erase the selected good slot.
    for(u32 off=0;off<256+h.n;off+=65536) {
        xfer(6);
        address(0xd8,a+off);
        if(!idle()) return 0;
    }
    if(!program(a+256,BUF,h.n)) return 0;
#else
    xfer(6);
    address(0xd8,a);
    if(!idle() || !program(a+256,BUF,h.n)) return 0;
#endif
    if(read_flash(a+256,0,h.n)!=h.crc || !program(a,(u32 *)&h,sizeof h)) return 0;
    Header test;
    return header(a,&test) && test.check==h.check;
}
