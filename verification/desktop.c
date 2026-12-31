// Native smoke test and raw RGB565 capture of the actual desktop renderer.
#include <stdio.h>
#include <assert.h>
static unsigned control;
static unsigned pages[2][640*480/2];
#define MC_VIDEO_CONTROL control
#define MC_VIDEO_STATUS control
#define MC_VIDEO_PAGE(n) ((volatile McPixel *)pages[(n)&1])
typedef struct {char name[16]; unsigned size,crc;} Entry;
#include "desktop.h"
int main(void) {
    Entry apps[4]={{"hello",1,0},{"pulse",1,0},{"colors",1,0},{0}};
    McFrame f=mc_begin();
    mc_rect(f,-2,-1,5,2,0xffff);
    assert(f.pixels[2]==65535 && !f.pixels[3] && !f.pixels[640]);
    mc_rect(f,637,479,10,10,1234);
    assert(f.pixels[307199]==1234 && !f.pixels[307196]);
    desktop(apps,0);
    assert(control==2);
    desktop(apps,3);
    assert(control==3 && pages[0][0]==0x08c508c5 && pages[1][0]==pages[0][0]);
    FILE *fp=fopen("desktop.raw","wb");
    assert(fp && fwrite(pages[0],sizeof(pages[0]),1,fp)==1);
    return fclose(fp);
}
