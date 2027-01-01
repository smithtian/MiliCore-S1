// Run the same RFB state machine against a recorded board frame on Windows.
#include <stdint.h>
static unsigned control=2;
static unsigned short pages[2][640*480];
#define MC_VIDEO_CONTROL control
#define MC_VIDEO_STATUS control
#define MC_VIDEO_PAGE(n) ((volatile McPixel *)pages[(n)&1])
static unsigned keys,clicks;
static void net_key(unsigned key) { keys=key; }
static void net_click(unsigned x,unsigned y) { clicks=(x<<16)|y; }
#define MC_ETHERNET 1
#define BARRIER() ((void)0)
static unsigned running,gui_active,dirty_generation,dirty_top,dirty_bottom,desk_slot=1,generation;
#include "rfb.h"
__declspec(dllexport) void change(unsigned slot,const void *data) {
    control^=1;
    memcpy(pages[control&1],data,sizeof pages[0]);
    desk_slot=slot;
    generation++;
}
__declspec(dllexport) unsigned events(int key) { return key?keys:clicks; }
__declspec(dllexport) void start(const void *pixels) {
    memcpy(pages[0],pixels,sizeof pages[0]);rfb_start();
}
__declspec(dllexport) int feed(const unsigned char *data,int n) {return rfb_input(data,n);}
__declspec(dllexport) int pull(unsigned char *dest) {
    rfb_generate(0,generation);
    int n=rfb.used-rfb.off;
    memcpy(dest,rfb.out+rfb.off,n);
    rfb.off=rfb.used;
    return n;
}
