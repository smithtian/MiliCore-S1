// UART, image integrity and timeout helpers shared by both stages.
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
