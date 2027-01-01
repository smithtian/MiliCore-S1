#pragma once
// RFB 3.3/3.7/3.8, one client. The link must be an isolated direct cable.
// No clipboard integration, filesystem access, or serial command forwarding.
#include <stdint.h>
#include <string.h>
#include "display.h"

#ifdef __riscv
#define SNAPSHOT(slot) ((McPixel *)(0x40400000u+((slot)<<20)))
#define SHADOW SNAPSHOT(rfb.slot)
#elif defined(MC_ETHERNET)
static McPixel test_pages[6][640*480];
#define SNAPSHOT(slot) test_pages[slot]
#define SHADOW SNAPSHOT(rfb.slot)
#else
static McPixel SHADOW[640*480];
#endif
enum { VERSION, SECURITY, INIT, NORMAL };
typedef struct {
    uint8_t in[23],out[1040]; // out+1 is word aligned for Hextile payloads
    unsigned state,have,need,skip,minor,used,off,enc_left,hextile;
    unsigned bytes,be,shift[3],max[3],buttons;
    unsigned pending,incremental,x,y,w,h;
    unsigned streaming,left,top,right,bottom,col,row,encoding;
    unsigned seen,mode,last,valid,slot,cache,stored;
} Rfb;
static Rfb rfb;
#define MC_CACHE 0x4d434331u
static unsigned get16(const uint8_t *b) { return (unsigned)b[0]*256+b[1]; }
static unsigned get32(const uint8_t *b) { return (get16(b)<<16)|get16(b+2); }
static void put8(unsigned v) { rfb.out[rfb.used++]=(uint8_t)v; }
static void put16(unsigned v) { put8(v>>8); put8(v); }
static void put32(unsigned v) { put16(v>>16); put16(v); }
static void rfb_start(void) {
    memset(&rfb,0,sizeof rfb);
    memcpy(rfb.out,"RFB 003.008\n",12);
    rfb.used=12; rfb.need=12;
    rfb.bytes=2;
    rfb.max[0]=31; rfb.max[1]=63; rfb.max[2]=31;
    rfb.shift[0]=11; rfb.shift[1]=5;
}
static int rfb_format(const uint8_t *p) {
    if((p[0]!=8 && p[0]!=16 && p[0]!=32) || !p[3] || p[1]>p[0]) return 0;
    unsigned mask=0;
    for(int i=0;i<3;i++) {
        unsigned m=get16(p+4+2*i),s=p[10+i];
        if(!m || m>255 || (m&(m+1)) || s>=p[0] || m>(0xffffffffu>>(32-p[0]+s)) || (mask&(m<<s))) return 0;
        mask|=m<<s; rfb.max[i]=m; rfb.shift[i]=s;
    }
    rfb.bytes=p[0]/8; rfb.be=p[2]; rfb.valid=rfb.stored=0;
    return 1;
}
static int rfb_message(void) {
    uint8_t *b=rfb.in;
    unsigned n=rfb.have;
    rfb.have=0; rfb.need=1;
    if(rfb.state==VERSION) {
        if(memcmp(b,"RFB 003.00",10) || b[11]!='\n' || (b[10]!='3' && b[10]!='7' && b[10]!='8')) return 0;
        rfb.minor=b[10]-'0';
        if(rfb.minor==3) { put32(1); rfb.state=INIT; }
        else { put8(1); put8(1); rfb.state=SECURITY; }
        return 1;
    }
    if(rfb.state==SECURITY) {
        if(b[0]!=1) return 0;
        if(rfb.minor==8) put32(0);
        rfb.state=INIT; return 1;
    }
    if(rfb.state==INIT) {
        const char *title="MiliOS 2.8 / MiliCore-S1";
        put16(640);put16(480);put8(16);put8(16);put8(0);put8(1);
        put16(31);put16(63);put16(31);put8(11);put8(5);put8(0);put8(0);put16(0);
        put32(strlen(title));while(*title) put8(*title++);
        rfb.state=NORMAL;return 1;
    }
    if(rfb.enc_left) {
        if(get32(b)==MC_CACHE) rfb.cache=1;
        if(get32(b)==5) rfb.hextile=1;
        if(--rfb.enc_left) rfb.need=4;
        return 1;
    }
    if(n==1) {
        static const uint8_t sizes[]={20,0,4,10,8,6,8};
        if(b[0]>6 || !sizes[b[0]]) return 0;
        rfb.need=sizes[b[0]];rfb.have=1;return 1;
    }
    switch(b[0]) {
    case 0: return !rfb.streaming && rfb_format(b+4);
    case 2:
        rfb.cache=rfb.stored=rfb.hextile=0;rfb.enc_left=get16(b+2);
        if(rfb.enc_left>1024) return 0;
        if(rfb.enc_left) rfb.need=4;
        break;
    case 3:
        rfb.x=get16(b+2);rfb.y=get16(b+4);rfb.w=get16(b+6);rfb.h=get16(b+8);
        if(rfb.x>=640 || rfb.y>=480 || !rfb.w || !rfb.h) return 0;
        if(rfb.x+rfb.w>640) rfb.w=640-rfb.x;
        if(rfb.y+rfb.h>480) rfb.h=480-rfb.y;
        rfb.incremental=b[1];rfb.pending=1;break;
    case 4: if(b[1]) net_key(get32(b+4));break;
    case 5: {
        unsigned x=get16(b+2),y=get16(b+4);
        unsigned pressed=b[1]&~rfb.buttons;
        rfb.buttons=b[1];
        if(x<640 && y<480 && (pressed&1)) net_click(x,y);
        if(pressed&4) net_key(0xff1b);
        break;
    }
    case 6: rfb.skip=get32(b+4); if(rfb.skip>1048576) return 0; break;
    default: return 0;
    }
    return 1;
}
static int rfb_input(const uint8_t *p,unsigned len) {
    while(len--) {
        if(rfb.skip) { rfb.skip--; p++; continue; }
        if(rfb.have>=sizeof rfb.in || (rfb.state!=NORMAL && rfb.used>sizeof rfb.out-80)) return 0;
        rfb.in[rfb.have++]=*p++;
        if(rfb.have==rfb.need && !rfb_message()) return 0;
    }
    return 1;
}
static int rgb565(void) {
    return rfb.bytes==2 && rfb.max[0]==31 && rfb.max[1]==63 && rfb.max[2]==31 &&
           rfb.shift[0]==11 && rfb.shift[1]==5 && !rfb.shift[2];
}
static void pixel(unsigned v) {
    if(!rgb565()) {
        v=((((v>>11)*rfb.max[0]+15)/31)<<rfb.shift[0])|
          (((((v>>5)&63)*rfb.max[1]+31)/63)<<rfb.shift[1])|
          ((((v&31)*rfb.max[2]+15)/31)<<rfb.shift[2]);
    }
    for(unsigned i=0;i<rfb.bytes;i++) put8(v>>(8*(rfb.be?rfb.bytes-1-i:i)));
}
// Freeze the requested rectangle before sending any data. Incremental updates
// return the bounding rectangle of changed pixels, not the entire desktop.
static void rfb_update(unsigned now,unsigned generation) {
    unsigned page=MC_VIDEO_STATUS&3;
    if(page<2) return;
    int partial=rfb.incremental && rfb.valid;
    unsigned start=rfb.y,end=rfb.y+rfb.h;
#ifdef MC_ETHERNET
    // LVGL publishes damage only for the most recent page flip. On skipped
    // generations, reconnect, or a cropped request, compare all requested rows.
    if(partial && generation==rfb.seen && page==rfb.mode &&
       (!running || gui_active || now-rfb.last<1200)) return;
    if(partial && generation==rfb.seen+1 && dirty_generation==generation &&
       rfb.w==640 && rfb.h==480 && page!=rfb.mode) {
        unsigned a=dirty_top,b=dirty_bottom;
        BARRIER();
        if(dirty_generation==generation && a<b && b<=480) { start=a;end=b; }
    }
#else
    if(partial && page==rfb.mode && generation==rfb.seen && now-rfb.last<1200) return;
#endif
    rfb.last=now;rfb.seen=generation;rfb.mode=page;
    unsigned save=0;
    McPixel *previous=SHADOW;
    unsigned x0=640,x1=0,y0=480,y1=0;
    volatile McPixel *front=MC_VIDEO_PAGE(page);
#ifdef MC_ETHERNET
    // Cache only complete desktop views. Compare every word before replaying
    // so that time, theme, directory or app changes cannot return a stale image.
    unsigned slot=desk_slot;
    if(!rfb.cache || !rfb.hextile || !rgb565() || rfb.be || running ||
       rfb.w!=640 || rfb.h!=480 || slot>5) slot=0;
    if(slot && partial && slot!=rfb.slot && (rfb.stored&(1u<<slot))) {
        typedef unsigned Word __attribute__((may_alias));
        const Word *saved=(const Word *)SNAPSHOT(slot);
        volatile Word *src=(volatile Word *)front;
        unsigned i=0;
        while(i<640*480/2 && saved[i]==src[i]) i++;
        if(i==640*480/2) {
            rfb.slot=slot;rfb.pending=0;
            put16(0);put16(1);put16(slot);put16(1);put32(0);put32(MC_CACHE);
            return;
        }
    }
    if(rfb.slot!=slot) {
        // Preserve all pixels on cropped requests before repurposing a slot.
        if(rfb.w!=640 || rfb.h!=480) memcpy(SNAPSHOT(slot),previous,640*480*2);
        else { start=0;end=480; }
        rfb.slot=slot;
    }
    if(slot) { save=slot;rfb.stored&=~(1u<<slot); }
#endif
    for(unsigned y=start;y<end;y++) {
        // Read two adjacent RGB565 pixels per aligned DDR access.
        if(!((rfb.x|rfb.w)&1)) {
            typedef unsigned Pair __attribute__((may_alias));
            unsigned i=y*640+rfb.x;
            volatile Pair *src=(volatile Pair *)(front+i);
            Pair *dst=(Pair *)(SHADOW+i);
            Pair *old=(Pair *)(previous+i);
            for(unsigned x=rfb.x;x<rfb.x+rfb.w;x+=2,src++,dst++,old++) {
                unsigned v=*src;
                if(partial && *old==v) {
                    if(previous!=SHADOW) *dst=v;
                    continue;
                }
                *dst=v;
                if(x<x0) x0=x;
                if(x+2>x1) x1=x+2;
                if(y<y0) y0=y;
                y1=y+1;
            }
            continue;
        }
        for(unsigned x=rfb.x;x<rfb.x+rfb.w;x++) {
            unsigned i=y*640+x; McPixel v=front[i];
            if(partial && SHADOW[i]==v) continue;
            SHADOW[i]=v;
            if(x<x0) x0=x;
            if(x>=x1) x1=x+1;
            if(y<y0) y0=y;
            y1=y+1;
        }
    }
    if(x1==0) return;
    if(rfb.w==640 && rfb.h==480) rfb.valid=1;
    rfb.pending=0;rfb.streaming=1;
    rfb.left=rfb.col=x0;rfb.top=rfb.row=y0;rfb.right=x1;rfb.bottom=y1;
    rfb.encoding=rfb.hextile?5:0;
    put16(0);put16(save?2:1);
    if(save) {
        // Client stores the completed update, even when only a patch follows.
        put16(save);put16(0);put32(0);put32(MC_CACHE);
        rfb.stored|=1u<<save;
    }
    put16(x0);put16(y0);put16(x1-x0);put16(y1-y0);put32(rfb.encoding);
}
static void rfb_generate(unsigned now,unsigned gen) {
    if(rfb.off<rfb.used) return;
    rfb.off=rfb.used=0;
    if(!rfb.streaming) { if(rfb.pending) rfb_update(now,gen); return; }
    if(!rfb.encoding) {
        while(rfb.used<1024) {
            pixel(SHADOW[rfb.row*640+rfb.col]);
            if(++rfb.col==rfb.right) {
                rfb.col=rfb.left;
                if(++rfb.row==rfb.bottom) { rfb.streaming=0; break; }
            }
        }
        return;
    }
    unsigned x=rfb.col,y=rfb.row,w=rfb.right-x,h=rfb.bottom-y;
    if(w>16) w=16;
    if(h>16) h=16;
    const McPixel *src=SHADOW+y*640+x;
    int solid=1;
    for(unsigned j=0;j<h && solid;j++) for(unsigned i=0;i<w;i++)
        if(src[j*640+i]!=src[0]) { solid=0;break; }
    if(solid) {put8(2);pixel(src[0]);}
    else {
        put8(1);
        if(rgb565() && !rfb.be && !(x&1) && w==16) {
            typedef unsigned Pair __attribute__((may_alias));
            Pair *dst=(Pair *)(rfb.out+1);
            for(unsigned j=0;j<h;j++) {
                const Pair *row=(const Pair *)(src+j*640);
                for(unsigned i=0;i<8;i++) *dst++=row[i];
            }
            rfb.used+=32*h;
        } else for(unsigned j=0;j<h;j++) for(unsigned i=0;i<w;i++) pixel(src[j*640+i]);
    }
    if((rfb.col+=w)==rfb.right) {
        rfb.col=rfb.left;
        if((rfb.row+=h)==rfb.bottom) rfb.streaming=0;
    }
}
