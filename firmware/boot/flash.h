// Micron 20 BA 18, 24-bit addresses. Two slots, header written last.
#define NOR REG(0x20004610u)
#define MORE 256u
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

static u32 xfer(u32 v) {
    NOR=v;
    u32 r;
    do { r=NOR; } while(r&MORE);
    return r&255;
}
static void address(u32 op,u32 a) {
    xfer(op|MORE);
    xfer((a>>16)|MORE);
    xfer(((a>>8)&255)|MORE);
    xfer((a&255)|(op==0xd8?0:MORE));
}
static int idle(void) {
    u32 start=read_cycle();
    do {
        xfer(MORE|5);
        if(!(xfer(0)&1)) return 1;
    } while(read_cycle()-start<CLOCK_HZ*5);
    return 0;
}
static int identify(void) {
    if(!idle()) return 0;
    xfer(0x19f);
    u32 a=xfer(MORE),b=xfer(MORE),c=xfer(0);
    return a==0x20 && b==0xba && c==0x18;
}
static u32 read_flash(u32 a,volatile u32 *out,u32 bytes) {
    u32 c=~0u;
    address(0x6b,a);
    xfer(0x500); // 8 turnaround clocks, IO0 released
    while(bytes) {
        u32 word=0;
        for(u32 k=0;k<32;k+=8) {
            bytes--;
            word|=xfer(bytes?0x300:0x200)<<k;
        }
        if(out) *out++=word;
        c=step(c,word);
    }
    return ~c;
}
static int program(u32 a,volatile u32 *p,u32 n) {
    volatile unsigned char *src=(volatile unsigned char *)p;
    for(u32 i=0;i<n;i++) {
        if(!(i&255)) { xfer(6); address(2,a+i); }
        int end=(i&255)==255 || i+1==n;
        xfer(src[i] | (end?0:MORE));
        if(end && !idle()) return 0;
    }
    return 1;
}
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
