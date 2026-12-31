#pragma once
// Single writer. Start a complete frame, then wait for vertical blank.
typedef unsigned short McPixel;
typedef struct { volatile McPixel *pixels; unsigned mode; } McFrame;
#define MC_RGB(r,g,b) ((McPixel)((((r)&248)<<8)|(((g)&252)<<3)|((b)>>3)))
#ifndef MC_VIDEO_CONTROL
#define MC_VIDEO_CONTROL (*(volatile unsigned *)0x20005000u)
#define MC_VIDEO_STATUS (*(volatile unsigned *)0x20005004u)
#define MC_VIDEO_PAGE(n) ((volatile McPixel *)(0x4fc00000u+((n)&1u)*0x100000u))
#endif
static inline int mc_video_wait(unsigned mode) {
    for(unsigned n=0;n<1000000;n++)
        if((MC_VIDEO_STATUS&3)==mode) return 1;
    return 0;
}
static inline McFrame mc_begin(void) {
    unsigned mode=MC_VIDEO_CONTROL&3;
    McFrame f={0,0};
    if(mc_video_wait(mode)) {
        f.mode=mode==2?3:2;
        f.pixels=MC_VIDEO_PAGE(f.mode);
    }
    return f;
}
static inline int mc_present(McFrame f) {
    if(!f.pixels) return 0;
    MC_VIDEO_CONTROL=f.mode;
    return mc_video_wait(f.mode);
}
static inline void mc_pixel(McFrame f,int x,int y,McPixel color) {
    if(f.pixels && (unsigned)x<640 && (unsigned)y<480) f.pixels[y*640+x]=color;
}
// V2.6 synchronous commands. Nonaligned edges stay on the CPU.
static inline void mc_span(McFrame f,unsigned offset,unsigned groups,unsigned color,int copy) {
    if(!f.pixels || !groups || groups>80 || (offset&7) || offset>640*480-groups*8) return;
#ifdef __riscv
    *(volatile unsigned *)(0x4fe00000u+offset*2)=(copy?0x80000000u:0u)|
        ((f.mode&1u)<<30)|((groups-1)<<16)|color;
#else
    volatile McPixel *src=MC_VIDEO_PAGE(f.mode^1);
    for(unsigned k=offset;k<offset+groups*8;k++) f.pixels[k]=copy?src[k]:color;
#endif
}
static inline void mc_copy_rect(McFrame f,unsigned x,unsigned y,unsigned w,unsigned h) {
    if(!f.pixels || x>=640 || y>=480) return;
    if(w>640-x) w=640-x;
    if(h>480-y) h=480-y;
    volatile McPixel *src=MC_VIDEO_PAGE(f.mode^1);
    for(unsigned i=0;i<h;i++) {
        unsigned k=(y+i)*640+x,end=k+w;
        while(k<end && (k&7)) { f.pixels[k]=src[k]; k++; }
        unsigned n=(end-k)/8;
        if(n) { mc_span(f,k,n,0,1); k+=n*8; }
        while(k<end) { f.pixels[k]=src[k]; k++; }
    }
}
static inline void mc_copy_front(McFrame f) {
    mc_copy_rect(f,0,0,640,480);
}
static inline void mc_rect(McFrame f,int x,int y,int w,int h,McPixel c) {
    if(!f.pixels || w<=0 || h<=0 || x>=640 || y>=480 || x<=-w || y<=-h) return;
    if(x<0) { w+=x; x=0; }
    if(y<0) { h+=y; y=0; }
    if(w>640-x) w=640-x;
    if(h>480-y) h=480-y;
    typedef unsigned __attribute__((may_alias)) Pair;
    for(int i=0;i<h;i++) {
        volatile McPixel *p=f.pixels+(y+i)*640+x;
        int n=w;
        unsigned offset=(y+i)*640+x;
        while(n && (offset&7)) { *p++=c; n--; offset++; }
        if(n>=8) {
            mc_span(f,offset,n/8,c,0);
            p+=n&~7;
            n&=7;
        }
        for(;n>=2;n-=2,p+=2) *(volatile Pair *)p=c*0x10001u;
        if(n) *p=c;
    }
}
