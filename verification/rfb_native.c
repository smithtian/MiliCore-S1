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
#include "rfb.h"
__declspec(dllexport) unsigned events(int key) { return key?keys:clicks; }
__declspec(dllexport) void start(const void *pixels) {
    memcpy(pages[0],pixels,sizeof pages[0]);rfb_start();
}
__declspec(dllexport) int feed(const unsigned char *data,int n) {return rfb_input(data,n);}
__declspec(dllexport) int pull(unsigned char *dest) {
    rfb_generate(0,0);
    int n=rfb.used-rfb.off;
    memcpy(dest,rfb.out+rfb.off,n);
    rfb.off=rfb.used;
    return n;
}
