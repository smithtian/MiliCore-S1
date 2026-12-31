#pragma once
#define NOR REG(0x20004610u)
#define MORE 256u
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
