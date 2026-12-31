#pragma once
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
